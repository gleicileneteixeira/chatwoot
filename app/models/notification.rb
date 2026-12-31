# == Schema Information
#
# Table name: notifications
#
#  id                   :bigint           not null, primary key
#  last_activity_at     :datetime
#  meta                 :jsonb
#  notification_type    :integer          not null
#  primary_actor_type   :string           not null
#  read_at              :datetime
#  secondary_actor_type :string
#  snoozed_until        :datetime
#  created_at           :datetime         not null
#  updated_at           :datetime         not null
#  account_id           :bigint           not null
#  primary_actor_id     :bigint           not null
#  secondary_actor_id   :bigint
#  user_id              :bigint           not null
#
# Indexes
#
#  idx_notifications_notification_type             (notification_type)
#  idx_notifications_performance                   (user_id,account_id,snoozed_until,read_at)
#  idx_notifications_read_at                       (read_at)
#  index_notifications_on_account_id               (account_id)
#  index_notifications_on_last_activity_at         (last_activity_at)
#  index_notifications_on_user_id                  (user_id)
#  uniq_primary_actor_per_account_notifications    (primary_actor_type,primary_actor_id)
#  uniq_secondary_actor_per_account_notifications  (secondary_actor_type,secondary_actor_id)
#

class Notification < ApplicationRecord
  include MessageFormatHelper
  belongs_to :account
  belongs_to :user

  belongs_to :primary_actor, polymorphic: true
  belongs_to :secondary_actor, polymorphic: true, optional: true

  NOTIFICATION_TYPES = {
    conversation_creation: 1,
    conversation_assignment: 2,
    assigned_conversation_new_message: 3,
    conversation_mention: 4,
    participating_conversation_new_message: 5,
    sla_missed_first_response: 6,
    sla_missed_next_response: 7,
    sla_missed_resolution: 8,
    # Avisos do sistema (não são conversa): caixa que falhou/desconectou e
    # agendamento vencendo/vencido. Título/corpo/ícone/link vão no meta.
    inbox_send_failed: 9,
    inbox_disconnected: 10,
    task_due_soon: 11,
    task_overdue: 12,
    lead_stale: 13,
    deal_stale: 14
  }.freeze

  SYSTEM_TYPES = %w[inbox_send_failed inbox_disconnected task_due_soon task_overdue lead_stale deal_stale].freeze

  enum notification_type: NOTIFICATION_TYPES

  before_create :set_last_activity_at
  after_create_commit :process_notification_delivery, :dispatch_create_event
  after_destroy_commit :dispatch_destroy_event
  after_update_commit :dispatch_update_event

  PRIMARY_ACTORS = %w[Conversation Inbox Event Deal].freeze

  def system?
    SYSTEM_TYPES.include?(notification_type)
  end

  def self.system_unread_count_for(user, account)
    where(user: user, account: account, read_at: nil,
          notification_type: SYSTEM_TYPES.map { |t| notification_types[t] }).count
  end

  def push_event_data
    # Secondary actor could be nil for cases like system assigning conversation
    payload = {
      id: id,
      notification_type: notification_type,
      primary_actor_type: primary_actor_type,
      primary_actor_id: primary_actor_id,
      read_at: read_at,
      secondary_actor: secondary_actor&.push_event_data,
      user: user&.push_event_data,
      created_at: created_at.to_i,
      last_activity_at: last_activity_at.to_i,
      snoozed_until: snoozed_until,
      meta: meta,
      account_id: account_id,
      # Para a janelinha com a aba aberta (tempo real): mesmo título/corpo do
      # push do servidor e se este tipo está ligado nas preferências push.
      browser_push_title: system? ? push_message_title : (primary_actor.present? ? browser_push_title : nil),
      browser_push_body: system? ? push_message_body : (primary_actor.present? ? browser_push_body : nil),
      push_enabled: user_subscribed_to_notification?('push')
    }
    payload.merge!(primary_actor_data) if primary_actor.present?
    payload
  end

  def fcm_push_data
    {
      id: id,
      account_id: account_id,
      notification_type: notification_type,
      primary_actor_id: primary_actor_id,
      primary_actor_type: primary_actor_type,
      primary_actor: primary_actor.respond_to?(:push_event_data) ? primary_actor.push_event_data.with_indifferent_access.slice('conversation_id', 'id') : { 'id' => primary_actor_id }
    }
  end

  # rubocop:disable Metrics/MethodLength
  def push_message_title
    return meta&.dig('title').to_s if system?

    # Grupo se identifica pelo nome do grupo (push do celular e lista);
    # quem mandou continua no corpo/prévia.
    return conversation_display_name if conversation&.group? && conversation_display_name.present?

    notification_title_map = {
      'conversation_creation' => 'notifications.notification_title.conversation_creation',
      'conversation_assignment' => 'notifications.notification_title.conversation_assignment',
      'assigned_conversation_new_message' => 'notifications.notification_title.assigned_conversation_new_message',
      'participating_conversation_new_message' => 'notifications.notification_title.assigned_conversation_new_message',
      'conversation_mention' => 'notifications.notification_title.conversation_mention',
      'sla_missed_first_response' => 'notifications.notification_title.sla_missed_first_response',
      'sla_missed_next_response' => 'notifications.notification_title.sla_missed_next_response',
      'sla_missed_resolution' => 'notifications.notification_title.sla_missed_resolution'
    }

    i18n_key = notification_title_map[notification_type]
    return '' unless i18n_key

    if notification_type == 'conversation_creation'
      I18n.t(i18n_key, display_id: conversation.display_id, inbox_name: primary_actor.inbox.name)
    elsif %w[conversation_assignment assigned_conversation_new_message participating_conversation_new_message
             conversation_mention].include?(notification_type)
      I18n.t(i18n_key, display_id: conversation.display_id)
    else
      I18n.t(i18n_key, display_id: primary_actor.display_id)
    end
  end
  # rubocop:enable Metrics/MethodLength

  def push_message_body
    return meta&.dig('body').to_s if system?

    case notification_type
    when 'conversation_creation', 'sla_missed_first_response'
      message_body(conversation.messages.incoming.first)
    when 'assigned_conversation_new_message', 'participating_conversation_new_message', 'conversation_mention'
      # Notificação só de recebimento: saída nunca vira texto de aviso.
      secondary_actor.is_a?(Message) && !secondary_actor.incoming? ? '' : message_body(secondary_actor)
    when 'conversation_assignment', 'sla_missed_next_response', 'sla_missed_resolution'
      message_body(conversation.messages.incoming.last)
    else
      ''
    end
  end

  # Prévia da lista de notificações: última mensagem real da conversa
  # (enviada ou recebida), para bater com o que está na tela da conversa.
  # Diferente do push, que continua mostrando a mensagem recebida que
  # disparou o aviso. Menção mantém o texto da menção.
  def preview_message_body
    return push_message_body if system? || notification_type == 'conversation_mention'

    last_message = conversation.messages.chat.last
    last_message ? message_body(last_message) : push_message_body
  end

  # Título identificado, igual no push e na lista do sininho:
  # "Maria (@maria.cnh) • TikTok Comentário", "Maria (@maria.cnh) • TikTok DM".
  # TikTok sem tipo vindo da ponte cai para nome + nome da caixa, sem inventar
  # comentário/DM. Grupo continua pelo nome do grupo; demais canais, só o nome.
  # Aviso do sistema continua título/corpo do meta (system?).
  def identified_title
    return push_message_title if system?
    return conversation_display_name.presence || push_message_title if conversation.group?

    origin = tiktok_origin
    name = conversation_display_name.presence
    if name.present? && origin.mention.present? && !name.downcase.include?(origin.username.downcase)
      name = "#{name} (#{origin.mention})"
    end
    suffix = origin.label
    suffix ||= conversation.inbox&.name if origin.tiktok?
    [name, suffix].compact_blank.join(' • ').presence || push_message_title
  end

  # Corpo identificado: texto da mensagem; comentário junta o vídeo de origem.
  def identified_body
    return push_message_body if system? || conversation.group?

    body = message_content(notification_message_actor)
    origin = tiktok_origin
    if origin.comment?
      body = "Comentou no post: #{body}"
      body = "#{body} • Post: #{origin.video_title}" if origin.video_title.present?
    end
    body
  end

  def browser_push_title
    identified_title
  end

  def browser_push_body
    identified_body
  end

  def conversation
    primary_actor if primary_actor_type == 'Conversation'
  end

  private

  def tiktok_origin
    @tiktok_origin ||= Conversations::TiktokOrigin.from(conversation, notification_message_actor)
  end

  def conversation_display_name
    if conversation.group?
      return conversation.group_title.presence || conversation.contact&.name
    end

    conversation.contact&.name || conversation.contact&.phone_number || conversation.contact&.email
  end

  def notification_message_actor
    case notification_type
    when 'conversation_creation', 'sla_missed_first_response'
      conversation.messages.incoming.first
    when 'assigned_conversation_new_message', 'participating_conversation_new_message', 'conversation_mention'
      secondary_actor
    when 'conversation_assignment', 'sla_missed_next_response', 'sla_missed_resolution'
      conversation.messages.incoming.last
    end
  end

  def message_body(actor)
    sender_name = sender_name(actor)
    content = message_content(actor)
    "#{sender_name}: #{content}"
  end

  def sender_name(actor)
    actor.try(:sender)&.name || ''
  end

  def message_content(actor)
    content = actor.try(:content)
    attachments = actor.try(:attachments)

    if content.present?
      transform_user_mention_content(content.truncate_words(10))
    elsif attachments.present?
      attachment_preview(actor, attachments.first)
    else
      localized { I18n.t('notifications.no_content') }
    end
  end

  # Prévia por tipo de mídia, no idioma da usuária/conta: áudio vira
  # "Áudio", não "Attachment" genérico em inglês.
  def attachment_preview(actor, attachment)
    type = actor.try(:content_type).to_s == 'sticker' ? 'sticker' : attachment.file_type.to_s
    localized do
      I18n.t("notifications.attachment_types.#{type}", default: I18n.t('notifications.attachment'))
    end
  end

  def localized(&)
    locale = user&.ui_settings&.dig('locale').presence || account&.locale
    available = I18n.available_locales.map(&:to_s)
    safe = available.include?(locale.to_s) ? locale.to_s : locale.to_s.split('_').first
    safe = I18n.default_locale.to_s unless available.include?(safe)
    I18n.with_locale(safe, &)
  end

  def process_notification_delivery
    Notification::PushNotificationJob.perform_later(self) if user_subscribed_to_notification?('push')

    # Should we do something about the case where user subscribed to both push and email ?
    # In future, we could probably add condition here to enqueue the job for 30 seconds later
    # when push enabled and then check in email job whether notification has been read already.
    Notification::EmailNotificationJob.perform_later(self) if user_subscribed_to_notification?('email')

    Notification::RemoveDuplicateNotificationJob.perform_later(self)
  end

  def user_subscribed_to_notification?(delivery_type)
    notification_setting = user.notification_settings.find_by(account_id: account.id)
    return system? && delivery_type == 'push' if notification_setting.blank?

    # Check if the user has subscribed to the specified type of notification
    notification_setting.public_send("#{delivery_type}_#{notification_type}?")
  end

  def dispatch_create_event
    Rails.configuration.dispatcher.dispatch(NOTIFICATION_CREATED, Time.zone.now, notification: self)
  end

  def dispatch_update_event
    Rails.configuration.dispatcher.dispatch(NOTIFICATION_UPDATED, Time.zone.now, notification: self)
  end

  def dispatch_destroy_event
    # Pass serialized data instead of ActiveRecord object to avoid DeserializationError
    # when the async EventDispatcherJob runs after the notification has been deleted
    Rails.configuration.dispatcher.dispatch(
      NOTIFICATION_DELETED,
      Time.zone.now,
      notification_data: {
        id: id,
        user_id: user_id,
        account_id: account_id
      }
    )
  end

  def set_last_activity_at
    self.last_activity_at = created_at
  end

  def primary_actor_data
    {
      primary_actor: primary_actor.respond_to?(:push_event_data) ? primary_actor.push_event_data : { id: primary_actor_id, meta: {} },
      # TODO: Rename push_message_title to push_message_body
      push_message_title: push_message_body,
      push_message_body: push_message_body,
      preview_message_body: preview_message_body
    }
  end
end
