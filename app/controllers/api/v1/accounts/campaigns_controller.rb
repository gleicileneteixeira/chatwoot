class Api::V1::Accounts::CampaignsController < Api::V1::Accounts::BaseController
  before_action :campaign, except: [:index, :create, :import_preview]
  before_action :check_authorization

  def index
    @campaigns = Current.account.campaigns.limit(200).order(created_at: :desc)
  end

  def show; end

  def create
    media_blob_signed_id = params.dig(:campaign, :media_blob_signed_id) || params[:media_blob_signed_id]
    @campaign = Current.account.campaigns.create!(campaign_params)
    attach_media_blob(@campaign, media_blob_signed_id)
    build_lead_logs(@campaign)
  end

  # Preview of a spreadsheet upload: counts and per-line errors, no records
  # are created until the campaign itself is created.
  def import_preview
    file = params[:file]
    return render json: { error: 'missing_file' }, status: :unprocessable_entity if file.blank?
    return render json: { error: 'file_too_large' }, status: :unprocessable_entity if file.size > 5.megabytes

    result = Campaigns::SpreadsheetImportService.new(account: Current.account, content: file.read).perform
    status = result[:error].present? ? :unprocessable_entity : :ok
    render json: result, status: status
  end

  def logs
    scope = @campaign.campaign_logs.order(:id)
    scope = scope.where(status: params[:status]) if CampaignLog.statuses.key?(params[:status].to_s)
    page = [params[:page].to_i, 1].max
    per_page = [[params[:per_page].to_i, 1].max, 200].min
    per_page = 50 if params[:per_page].blank?
    render json: {
      counts: @campaign.campaign_logs.group(:status).count,
      total: scope.count,
      logs: scope.offset((page - 1) * per_page).limit(per_page).map { |log| serialize_log(log) }
    }
  end

  def pause
    return render json: { error: 'not_pausable' }, status: :unprocessable_entity unless @campaign.pause!

    render :show
  end

  def resume
    return render json: { error: 'not_resumable' }, status: :unprocessable_entity unless @campaign.resume!

    render :show
  end

  def cancel
    return render json: { error: 'not_cancellable' }, status: :unprocessable_entity unless @campaign.cancel!

    render :show
  end

  def update
    @campaign.update!(campaign_params)
  end

  def destroy
    @campaign.destroy!
    head :ok
  end

  def duplicate
    original_campaign = @campaign
    @campaign = Current.account.campaigns.create!(duplicate_campaign_params)
    attach_duplicate_media(original_campaign)
    build_lead_logs(@campaign)
    render :create
  end

  private

  def build_lead_logs(campaign)
    return unless campaign.lead_tracking?

    manual_entries = Array(campaign.audience).reject { |entry| entry.is_a?(Hash) && entry['type'] == 'Label' }
    Campaigns::LeadLogBuilder.new(campaign: campaign).perform(manual_entries)
  end

  def serialize_log(log)
    {
      id: log.id, name: log.name, phone_number: log.phone_number, status: log.status,
      reason: log.reason, variables: log.variables, sent_at: log.sent_at,
      contact_id: log.contact_id, created_at: log.created_at, updated_at: log.updated_at
    }
  end

  def campaign
    @campaign ||= Current.account.campaigns.find_by(display_id: params[:id])
  end

  def campaign_params
    fields = [:title, :description, :message, :enabled, :trigger_only_during_business_hours, :inbox_id, :sender_id,
              :scheduled_at, :interval_between_messages_seconds, :interval_between_contacts_seconds, :randomize_sender]
    fields << { trigger_rules: {} }
    fields << { template_params: {} }
    fields << { sender_inbox_ids: [] }
    fields << { send_window: [:enabled, :start_time, :end_time, :timezone, { days: [] }] }
    fields << { message_steps: [:kind, :content, :media_blob_signed_id] }
    inbox_id = params[:inbox_id] || params.dig(:campaign, :inbox_id)
    fields << if Inbox.find_by(id: inbox_id)&.channel.try(:provider) == 'unoapi'
                { audience: [:type, :id, :name, :phone_number, :identifier, :due_at, :value, :scheduled_at, :email,
                             :wait_for_seconds, :source, { variables: {} }] }
              else
                { audience: [:type, :id] }
              end
    fields << :media
    permitted = params.require(:campaign).permit(fields)
    [:audience, :template_params, :trigger_rules, :message_steps, :sender_inbox_ids, :send_window].each do |key|
      next unless permitted[key].is_a?(String)

      begin
        permitted[key] = JSON.parse(permitted[key])
      rescue JSON::ParserError
        # keep original string
      end
    end
    permitted
  end

  def duplicate_campaign_params
    base = @campaign.attributes.slice(
      'title',
      'description',
      'message',
      'enabled',
      'trigger_only_during_business_hours',
      'inbox_id',
      'sender_id',
      'scheduled_at',
      'campaign_type',
      'interval_between_messages_seconds',
      'interval_between_contacts_seconds',
      'randomize_sender',
      'sender_inbox_ids',
      'message_steps',
      'send_window'
    )
    base['template_params'] = @campaign.template_params
    base['trigger_rules'] = @campaign.trigger_rules
    base['audience'] = normalize_audience_for_duplicate(@campaign.audience)
    base
  end

  def normalize_audience_for_duplicate(audience)
    return [] if audience.blank?

    audience.map do |entry|
      entry.except('status', 'audience_id')
    end
  end

  def attach_duplicate_media(original_campaign)
    return unless original_campaign.media&.attached?
    return if @campaign.media.attached?

    @campaign.media.attach(original_campaign.media.blob)
  end

  def attach_media_blob(campaign, signed_id)
    return if signed_id.blank?

    campaign.media.attach(signed_id)
  end
end
