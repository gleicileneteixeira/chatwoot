# == Schema Information
#
# Table name: campaigns
#
#  id                                 :bigint           not null, primary key
#  audience                           :jsonb
#  campaign_status                    :integer          default("active"), not null
#  campaign_type                      :integer          default("ongoing"), not null
#  description                        :text
#  enabled                            :boolean          default(TRUE)
#  message                            :text             not null
#  scheduled_at                       :datetime
#  template_params                    :jsonb
#  title                              :string           not null
#  trigger_only_during_business_hours :boolean          default(FALSE)
#  trigger_rules                      :jsonb
#  created_at                         :datetime         not null
#  updated_at                         :datetime         not null
#  account_id                         :bigint           not null
#  display_id                         :integer          not null
#  inbox_id                           :bigint           not null
#  sender_id                          :integer
#
# Indexes
#
#  index_campaigns_on_account_id       (account_id)
#  index_campaigns_on_campaign_status  (campaign_status)
#  index_campaigns_on_campaign_type    (campaign_type)
#  index_campaigns_on_inbox_id         (inbox_id)
#  index_campaigns_on_scheduled_at     (scheduled_at)
#
class Campaign < ApplicationRecord
  include UrlHelper
  has_one_attached :media

  validates :account_id, presence: true
  validates :inbox_id, presence: true
  validates :title, presence: true
  validates :message, presence: true
  validates :interval_between_messages_seconds,
            numericality: { only_integer: true, greater_than_or_equal_to: 0, allow_nil: true }
  validates :interval_between_contacts_seconds,
            numericality: { only_integer: true, greater_than_or_equal_to: 0, allow_nil: true }
  validate :validate_campaign_inbox
  validate :validate_url
  validate :validate_media_type
  validate :prevent_completed_campaign_from_update, on: :update
  validate :sender_must_belong_to_account
  validate :inbox_must_belong_to_account
  validate :validate_send_window

  belongs_to :account
  belongs_to :inbox
  belongs_to :sender, class_name: 'User', optional: true

  enum campaign_type: { ongoing: 0, one_off: 1 }
  # TODO : enabled attribute is unneccessary . lets move that to the campaign status with additional statuses like draft, disabled etc.
  enum campaign_status: { active: 0, completed: 1, processing: 2, paused: 3, cancelled: 4 }

  has_many :conversations, dependent: :nullify, autosave: true
  has_many :campaign_logs, dependent: :destroy

  before_validation :ensure_correct_campaign_attributes
  after_commit :set_display_id, unless: :display_id?
  after_destroy_commit :invalidate_filtered_unread_count_filters

  def trigger!
    return unless one_off?
    return if paused? || cancelled?
    return unless feature_enabled?
    return reschedule_to_next_window! if send_window_enabled? && !within_send_window?
    return unless mark_processing!

    execute_campaign
  end

  # Campaigns built from a spreadsheet (or with a send window) track one
  # campaign_log per lead; plain campaigns keep the legacy behaviour.
  def lead_tracking?
    send_window_enabled? || Array(audience).any? { |entry| entry.is_a?(Hash) && entry['source'] == 'spreadsheet' }
  end

  def send_window_enabled?
    window = send_window || {}
    window['enabled'] == true && Array(window['days']).any? && window['start_time'].present? && window['end_time'].present?
  end

  def send_window_timezone
    name = (send_window || {})['timezone'].presence || inbox&.timezone.presence || 'UTC'
    ActiveSupport::TimeZone[name] || ActiveSupport::TimeZone['UTC']
  end

  def within_send_window?(time = Time.current)
    return true unless send_window_enabled?

    local = time.in_time_zone(send_window_timezone)
    return false unless Array(send_window['days']).map(&:to_i).include?(local.wday)

    minutes = (local.hour * 60) + local.min
    minutes >= window_minutes(send_window['start_time']) && minutes < window_minutes(send_window['end_time'])
  end

  # Next moment the window opens, searching up to 8 days ahead.
  def next_send_window_time(from = Time.current)
    return from unless send_window_enabled?

    zone = send_window_timezone
    days = Array(send_window['days']).map(&:to_i)
    start_minutes = window_minutes(send_window['start_time'])
    (0..8).each do |offset|
      date = from.in_time_zone(zone).to_date + offset
      next unless days.include?(date.wday)

      candidate = zone.local(date.year, date.month, date.day, start_minutes / 60, start_minutes % 60)
      return candidate if candidate > from && within_send_window?(candidate)
    end
    from + 1.day
  end

  def pause!
    return false unless active? || processing?

    update!(campaign_status: :paused)
  end

  def resume!
    return false unless paused?

    if dispatch_started?
      update!(campaign_status: :processing)
    else
      update!(campaign_status: :active)
      Campaigns::TriggerOneoffCampaignJob.perform_later(self) if scheduled_at.blank? || scheduled_at <= Time.current
    end
    true
  end

  def cancel!
    return false if completed? || cancelled?

    transaction do
      update!(campaign_status: :cancelled)
      campaign_logs.pending.update_all(status: 'skipped', reason: 'cancelled', updated_at: Time.current) # rubocop:disable Rails/SkipsModelValidations
    end
    true
  end

  def dispatch_started?
    campaign_logs.where(status: %w[sent failed]).exists? ||
      Array(audience).any? { |entry| entry.is_a?(Hash) && entry['status'] == 'scheduled' }
  end

  # Marks the campaign completed once every tracked lead reached a final
  # state. Called by the sending job after each lead finishes.
  def complete_if_all_leads_done!
    return unless processing?
    return if campaign_logs.pending.exists?

    update!(campaign_status: :completed)
  end

  # Steps of the message sequence, as stored in message_steps. Falls back to
  # the legacy single message when no sequence was configured, so campaigns
  # created before sequences existed keep working exactly as before.
  # Each step is a hash: { 'kind' => 'text'|'image', 'content' => String,
  # 'media_blob_signed_id' => String (image steps only) }.
  def sequence_steps
    steps = Array(message_steps).select do |step|
      next false unless step.is_a?(Hash)

      step['content'].present? || (step['kind'] == 'image' && step['media_blob_signed_id'].present?)
    end
    return [{ 'kind' => 'text', 'content' => message }] if steps.blank?

    steps
  end

  # Wait between two messages of the sequence for the same contact.
  def step_interval_seconds
    interval_between_messages_seconds || 30
  end

  # Which inbox (WhatsApp number) sends the next message. When randomize_sender
  # is on and extra sender inboxes were configured, one of them is picked at
  # random per contact; otherwise the campaign's own inbox is used.
  def sender_inbox_for_dispatch
    return inbox_id unless randomize_sender

    ids = Array(sender_inbox_ids).map { |id| Integer(id, exception: false) }.compact.select(&:positive?)
    return inbox_id if ids.blank?

    valid_ids = account.inboxes.where(id: ids).filter do |candidate|
      candidate.channel_type == 'Channel::Whatsapp' && candidate.channel&.provider == 'unoapi'
    end.map(&:id)
    return inbox_id if valid_ids.blank?

    valid_ids.sample
  end

  private

  def window_minutes(value)
    hour, minute = value.to_s.split(':').map(&:to_i)
    (hour * 60) + minute
  end

  def reschedule_to_next_window!
    next_time = next_send_window_time
    # rubocop:disable Rails/SkipsModelValidations
    update_column(:scheduled_at, next_time)
    # rubocop:enable Rails/SkipsModelValidations
    Rails.logger.info("[Campaign #{id}] Outside send window, rescheduled to #{next_time}")
    false
  end

  def validate_send_window
    window = send_window || {}
    return unless window['enabled'] == true

    days = Array(window['days']).map { |day| Integer(day, exception: false) }
    errors.add(:send_window, 'days are invalid') if days.empty? || days.any? { |day| day.nil? || day.negative? || day > 6 }
    %w[start_time end_time].each do |key|
      errors.add(:send_window, "#{key} is invalid") unless window[key].to_s.match?(/\A([01]\d|2[0-3]):[0-5]\d\z/)
    end
    return if errors[:send_window].any?

    errors.add(:send_window, 'end_time must be after start_time') if window_minutes(window['end_time']) <= window_minutes(window['start_time'])
  end

  def feature_enabled?
    inbox.inbox_type != 'Whatsapp' || account.feature_enabled?(:whatsapp_campaign)
  end

  def mark_processing!
    # Multiple scheduler jobs can pick the same active campaign; lock before flipping status to avoid duplicate sends.
    with_lock do
      next if completed? || processing?

      processing!
    end
  end

  def execute_campaign
    case inbox.inbox_type
    when 'Twilio SMS'
      Twilio::OneoffSmsCampaignService.new(campaign: self).perform
    when 'Sms'
      Sms::OneoffSmsCampaignService.new(campaign: self).perform
    when 'Whatsapp'
      if inbox.channel_type == 'Channel::Whatsapp' && inbox&.channel&.provider == 'unoapi'
        Whatsapp::OneoffUnoapiCampaignService.new(campaign: self).perform
      elsif account.feature_enabled?(:whatsapp_campaign)
        Whatsapp::OneoffCampaignService.new(campaign: self).perform
      end
    end
  end

  def invalidate_filtered_unread_count_filters
    filters_changed = ::Conversations::UnreadCounts::FilteredCountInvalidator.new(account).conversation_changed!
    dispatch_account_cache_invalidated if filters_changed
  end

  def dispatch_account_cache_invalidated
    Rails.configuration.dispatcher.dispatch(ACCOUNT_CACHE_INVALIDATED, Time.zone.now, account: account, cache_keys: account.cache_keys)
  end

  def set_display_id
    reload
  rescue ActiveRecord::RecordNotFound
    Rails.logger.error("Ignore raise ActiveRecord::RecordNotFound on load campaign id #{id}")
  end

  def validate_campaign_inbox
    return unless inbox

    errors.add :inbox, 'Unsupported Inbox type' unless ['Website', 'Twilio SMS', 'Sms', 'Whatsapp'].include? inbox.inbox_type
    return unless inbox.inbox_type == 'Whatsapp' && inbox.channel.provider != 'unoapi'

    errors.add :inbox, 'Unsupported Whatsapp provider'
  end

  # TO-DO we clean up with better validations when campaigns evolve into more inboxes
  def ensure_correct_campaign_attributes
    return if inbox.blank?

    if ['Twilio SMS', 'Sms', 'Whatsapp'].include?(inbox.inbox_type)
      self.campaign_type = 'one_off'
      self.scheduled_at ||= Time.now.utc
    else
      self.campaign_type = 'ongoing'
      self.scheduled_at = nil
    end
  end

  def validate_url
    return unless trigger_rules['url']

    use_http_protocol = trigger_rules['url'].starts_with?('http://') || trigger_rules['url'].starts_with?('https://')
    errors.add(:url, 'invalid') if inbox.inbox_type == 'Website' && !use_http_protocol
  end

  def inbox_must_belong_to_account
    return unless inbox

    return if inbox.account_id == account_id

    errors.add(:inbox_id, 'must belong to the same account as the campaign')
  end

  def sender_must_belong_to_account
    return unless sender

    return if account.users.exists?(id: sender.id)

    errors.add(:sender_id, 'must belong to the same account as the campaign')
  end

  def prevent_completed_campaign_from_update
    errors.add :status, 'The campaign is already completed' if !campaign_status_changed? && completed?
  end

  def validate_media_type
    return unless media.attached?

    content_type = media.blob&.content_type.to_s
    is_media = content_type.start_with?('image/', 'video/')
    errors.add(:media, 'must be an image or video') unless is_media
  end

  # creating db triggers
  trigger.before(:insert).for_each(:row) do
    "NEW.display_id := nextval('camp_dpid_seq_' || NEW.account_id);"
  end
end
