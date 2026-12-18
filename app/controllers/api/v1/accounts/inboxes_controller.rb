class Api::V1::Accounts::InboxesController < Api::V1::Accounts::BaseController
  include Api::V1::InboxesHelper
  before_action :fetch_inbox, except: [:index, :create]
  before_action :fetch_agent_bot, only: [:set_agent_bot]
  # we are already handling the authorization in fetch inbox
  before_action :check_authorization, except: [:show]

  include Api::V1::Accounts::Concerns::WhatsappHealthManagement

  def index
    scoped = policy_scope(Current.account.inboxes)
    @inboxes = scoped.includes(:channel, :portal, :working_hours, { avatar_attachment: :blob }).order_by_name
  end

  def show; end

  # Deprecated: This API will be removed in 2.7.0
  def assignable_agents
    @assignable_agents = @inbox.assignable_agents
  end

  def campaigns
    @campaigns = @inbox.campaigns
  end

  def avatar
    @inbox.avatar.attachment.destroy! if @inbox.avatar.attached?
    head :ok
  end

  def create
    ActiveRecord::Base.transaction do
      channel = create_channel
      defaults = { name: inbox_name(channel), channel: channel,
                   lock_to_single_conversation: channel.try(:provider) == 'unoapi' }
      @inbox = Current.account.inboxes.build(defaults.merge(permitted_params.except(:channel)))
      @inbox.save!
    end
    # After the transaction commits: register the inbox on the TikTok bridge.
    # Never blocks inbox creation — the service swallows bridge failures.
    register_tiktok_lite_on_bridge if @inbox&.tiktok_lite?
    # Same idea for Whatsapp Lite: create the WAHA session with the Chatwoot
    # webhook already configured. Never blocks inbox creation.
    create_whatsapp_lite_session if @inbox&.whatsapp_lite?
  end

  def update
    continue_update = false

    ActiveRecord::Base.transaction do
      continue_update = update_branded_email_layout
      raise ActiveRecord::Rollback unless continue_update

      inbox_params = permitted_params.except(:channel, :csat_config)
      inbox_params[:csat_config] = format_csat_config(permitted_params[:csat_config]) if permitted_params[:csat_config].present?
      @inbox.update!(inbox_params)
      update_inbox_working_hours
      update_channel if channel_update_required?
    end

    return unless continue_update
  end

  def agent_bot
    @agent_bot = @inbox.agent_bot
  end

  def set_agent_bot
    if @agent_bot
      agent_bot_inbox = @inbox.agent_bot_inbox || AgentBotInbox.new(inbox: @inbox)
      agent_bot_inbox.agent_bot = @agent_bot
      agent_bot_inbox.save!
    elsif @inbox.agent_bot_inbox.present?
      @inbox.agent_bot_inbox.destroy!
    end
    head :ok
  end

  def reset_secret
    return head :not_found unless @inbox.api?

    @inbox.channel.reset_secret!
  end

  # Rotaciona o segredo de verificação de identidade (HMAC) da caixa de
  # site/API. Sessões já verificadas não quebram: o hmac_verified fica
  # gravado no contact_inbox e o token de sessão do widget não deriva
  # deste segredo. Só identificações novas (set_user/identifier_hash)
  # passam a exigir o segredo novo, então o site precisa ser atualizado.
  def reset_hmac_token
    return head :not_found unless @inbox.web_widget? || @inbox.api?

    @inbox.channel.regenerate_hmac_token
  end

  def retry_tiktok_lite_registration
    return head :not_found unless @inbox.tiktok_lite?

    service = TiktokLite::BridgeRegistrationService.new(@inbox)
    render json: { bridge_registration_status: service.call, bridge_error: service.last_error }
  end

  # URL da página da ponte com o token, só no clique do botão da tela
  # da caixa (admin, pela autorização padrão de caixas). O token não
  # vai em nenhuma outra resposta nem fica visível na tela: o
  # navegador abre a URL direto em nova guia.
  def tiktok_lite_bridge_page_url
    return head :not_found unless @inbox.tiktok_lite?

    config = TiktokLite::BridgeRegistrationService.new(@inbox)
    url = config.bridge_page_url
    return render json: { error: config.bridge_missing_reason } if url.blank?

    render json: { url: url }
  end

  def retry_whatsapp_lite_session
    return head :not_found unless @inbox.whatsapp_lite?

    render json: { waha_session_status: WhatsappLite::WahaSessionService.new(@inbox).call }
  end

  def whatsapp_lite_login_state
    return head :not_found unless @inbox.whatsapp_lite?

    state = WhatsappLite::WahaLoginService.new(@inbox).login_state
    return render json: { error: 'waha_unreachable' } if state.blank? || !state.is_a?(Hash)

    # O WAHA pode devolver a sessão fora do formato esperado: sem essa
    # guarda o .dig quebra com 500 e o QR nunca aparece no Chatwoot.
    render json: {
      state: state['state'],
      status: state['status'],
      username: state['pushName'],
      phone: state['phone'],
      qr_image: state['qr_image'],
      error: nil
    }
  end

  def whatsapp_lite_login_qr
    return head :not_found unless @inbox.whatsapp_lite?

    qr_image = WhatsappLite::WahaLoginService.new(@inbox).request_qr
    render json: { ok: qr_image.present?, qr_image: qr_image }
  end

  def whatsapp_lite_logout
    return head :not_found unless @inbox.whatsapp_lite?

    render json: { ok: WhatsappLite::WahaLoginService.new(@inbox).logout }
  end

  def tiktok_lite_login_state
    return head :not_found unless @inbox.tiktok_lite?

    service = TiktokLite::BridgeLoginService.new(@inbox)
    state = service.login_state
    if state.blank? || !state.is_a?(Hash)
      return render json: { error: 'bridge_unreachable', bridge_error: service.last_error }
    end

    # O TikSocket pode devolver prompt/profile/qr fora do formato
    # esperado (texto, lista ou nulo): sem essa guarda o .to_h/.dig
    # quebra com 500 e o QR nunca aparece no Chatwoot.
    prompt = state['prompt'].is_a?(Hash) ? state['prompt'] : {}
    profile = state['profile'].is_a?(Hash) ? state['profile'] : {}
    qr = state['qr'].is_a?(Hash) ? state['qr'] : {}
    render json: {
      state: state['state'],
      status: state['status'],
      username: profile['username'].presence || profile['nickname'],
      qr_image: qr['image'],
      prompt: {
        title: prompt['title'],
        lines: prompt['lines'] || [],
        needs_code: prompt['needs_code'] == true,
        captcha: prompt['captcha'] == true,
        has_screenshot: prompt['has_screenshot'] == true
      },
      error: nil
    }
  end

  def tiktok_lite_login_qr
    return head :not_found unless @inbox.tiktok_lite?

    render json: { ok: TiktokLite::BridgeLoginService.new(@inbox).request_qr }
  end

  def tiktok_lite_login_email
    return head :not_found unless @inbox.tiktok_lite?

    result = TiktokLite::BridgeLoginService.new(@inbox).request_email_code
    render json: { ok: result[:ok], error: result[:error] }
  end

  def tiktok_lite_login_code
    return head :not_found unless @inbox.tiktok_lite?

    result = TiktokLite::BridgeLoginService.new(@inbox).submit_code(params[:code])
    render json: { ok: result[:ok], error: result[:error] }
  end

  def tiktok_lite_login_tap
    return head :not_found unless @inbox.tiktok_lite?

    service = TiktokLite::BridgeLoginService.new(@inbox)
    render json: { ok: service.submit_tap(x: params[:x].to_f, y: params[:y].to_f, x2: params[:x2].to_f, y2: params[:y2].to_f) }
  end

  def tiktok_lite_login_puzzle
    return head :not_found unless @inbox.tiktok_lite?

    screenshot = TiktokLite::BridgeLoginService.new(@inbox).puzzle_screenshot
    return render json: { error: 'screenshot_unavailable' }, status: :bad_gateway if screenshot.blank?

    bytes, content_type = screenshot
    send_data bytes, type: content_type, disposition: 'inline'
  end

  def destroy
    ::DeleteObjectJob.perform_later(@inbox, Current.user, request.ip) if @inbox.present?
    render status: :ok, json: { message: I18n.t('messages.inbox_deletetion_response') }
  end

  private

  def fetch_inbox
    @inbox = Current.account.inboxes.find(params[:id])
    authorize @inbox, :show?
  end

  def register_tiktok_lite_on_bridge
    @inbox.bridge_registration_status = TiktokLite::BridgeRegistrationService.new(@inbox).call
  end

  def create_whatsapp_lite_session
    WhatsappLite::WahaSessionService.new(@inbox).call
  end

  def fetch_agent_bot
    @agent_bot = AgentBot.accessible_to(Current.account).find(params[:agent_bot]) if params[:agent_bot]
  end

  def create_channel
    return unless allowed_channel_types.include?(permitted_params[:channel][:type])

    account_channels_method.create!(permitted_params(channel_type_from_params::EDITABLE_ATTRS)[:channel].except(:type))
  end

  def allowed_channel_types
    %w[web_widget api email line telegram whatsapp sms tiktok_lite whatsapp_lite internal]
  end

  def update_inbox_working_hours
    @inbox.update_working_hours(params.permit(working_hours: Inbox::OFFISABLE_ATTRS)[:working_hours]) if params[:working_hours]
  end

  def update_channel
    channel_attributes = get_channel_attributes(@inbox.channel_type)
    return if permitted_params(channel_attributes)[:channel].blank?

    validate_and_update_email_channel(channel_attributes) if @inbox.inbox_type == 'Email'

    reauthorize_and_update_channel(channel_attributes)
    update_channel_feature_flags
  end

  def channel_update_required?
    permitted_params(get_channel_attributes(@inbox.channel_type))[:channel].present?
  end

  def validate_and_update_email_channel(channel_attributes)
    validate_email_channel(channel_attributes)
  rescue StandardError => e
    render json: { message: e }, status: :unprocessable_entity and return
  end

  def reauthorize_and_update_channel(channel_attributes)
    @inbox.channel.update!(permitted_params(channel_attributes)[:channel])
    @inbox.channel.reauthorized! if @inbox.channel.respond_to?(:reauthorized!)
  end

  def update_channel_feature_flags
    return unless @inbox.web_widget?
    return unless permitted_params(Channel::WebWidget::EDITABLE_ATTRS)[:channel].key? :selected_feature_flags

    @inbox.channel.selected_feature_flags = permitted_params(Channel::WebWidget::EDITABLE_ATTRS)[:channel][:selected_feature_flags]
    @inbox.channel.save!
  end

  def format_csat_config(config)
    formatted = {
      'display_type' => config['display_type'] || 'emoji',
      'message' => config['message'] || '',
      :survey_rules => {
        'operator' => config.dig('survey_rules', 'operator') || 'contains',
        'values' => config.dig('survey_rules', 'values') || []
      },
      'button_text' => config['button_text'] || 'Please rate us',
      'language' => config['language'] || 'en'
    }
    format_template_config(config, formatted)
    formatted
  end

  def format_template_config(config, formatted)
    formatted['template'] = config['template'] if config['template'].present?
  end

  def update_branded_email_layout
    return true unless params.key?(:branded_email_layout)

    branded_email_layout = normalized_branded_email_layout

    unless Current.account.feature_enabled?(:branded_email_templates)
      return true if branded_email_layout.blank?

      render_could_not_create_error('Branded email templates feature is not enabled')
      return false
    end

    unless @inbox.email?
      return true if branded_email_layout.blank?

      render_could_not_create_error('Branded email layout is only supported for email inboxes')
      return false
    end

    @inbox.update_branded_email_layout!(branded_email_layout)
    true
  rescue ActiveRecord::RecordInvalid => e
    render_could_not_create_error(e.record.errors.full_messages.join(', '))
    false
  end

  def normalized_branded_email_layout = params[:branded_email_layout] == 'null' ? nil : params[:branded_email_layout]

  def inbox_attributes
    [:name, :avatar, :greeting_enabled, :greeting_message, :enable_email_collect, :csat_survey_enabled,
     :enable_auto_assignment, :working_hours_enabled, :out_of_office_message, :timezone, :allow_messages_after_resolved,
     :out_of_office_send_to_groups, :lock_to_single_conversation, :portal_id, :sender_name_type, :business_name,
     { csat_config: [:display_type, :message, :button_text, :language,
                     { survey_rules: [:operator, { values: [] }],
                       template: [:name, :template_id, :friendly_name, :content_sid, :approval_sid, :created_at, :language, :status] }] }]
  end

  def permitted_params(channel_attributes = [])
    # We will remove this line after fixing https://linear.app/chatwoot/issue/CW-1567/null-value-passed-as-null-string-to-backend
    params.each { |k, v| params[k] = params[k] == 'null' ? nil : v }
    params.permit(*inbox_attributes, channel: [:type, *channel_attributes])
  end

  def channel_type_from_params
    {
      'web_widget' => Channel::WebWidget,
      'api' => Channel::Api,
      'email' => Channel::Email,
      'line' => Channel::Line,
      'telegram' => Channel::Telegram,
      'whatsapp' => Channel::Whatsapp,
      'sms' => Channel::Sms,
      'tiktok_lite' => Channel::TiktokLite,
      'whatsapp_lite' => Channel::WhatsappLite,
      'internal' => Channel::Internal
    }[permitted_params[:channel][:type]]
  end

  def get_channel_attributes(channel_type)
    channel_type.constantize.const_defined?(:EDITABLE_ATTRS) ? channel_type.constantize::EDITABLE_ATTRS.presence : []
  end
end

Api::V1::Accounts::InboxesController.prepend_mod_with('Api::V1::Accounts::InboxesController')
