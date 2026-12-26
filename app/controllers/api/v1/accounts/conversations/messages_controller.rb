class Api::V1::Accounts::Conversations::MessagesController < Api::V1::Accounts::Conversations::BaseController
  before_action :ensure_api_inbox, only: :update

  def index
    @messages = message_finder.perform
  end

  def edit
    edited_content = permitted_params[:content].to_s
    edit_sent = Whatsapp::EditMessageService.new(message: message, content: edited_content).perform
    return render json: { error: 'Could not edit message' }, status: :unprocessable_entity unless edit_sent

    @message = message.reload
  end

  def create
    return render_tiktok_without_identifier if tiktok_reply_without_identifier? && !params[:private]

    user = Current.user || @resource
    mb = Messages::MessageBuilder.new(user, @conversation, params)
    @message = mb.perform
  rescue StandardError => e
    render_could_not_create_error(e.message)
  end

  def update
    Messages::StatusUpdateService.new(message, permitted_params[:status], permitted_params[:external_error]).perform
    @message = message
  end

  def destroy
    ActiveRecord::Base.transaction do
      message.update!(content: I18n.t('conversations.messages.deleted'), content_type: :text, content_attributes: { deleted: true })
      message.attachments.destroy_all
    end
  end

  def retry
    return if message.blank?
    return render_tiktok_without_identifier if tiktok_reply_without_identifier?

    service = Messages::StatusUpdateService.new(message, 'sent')
    service.perform
    message.update!(content_attributes: retry_content_attributes, source_id: nil)
    if message.inbox&.tiktok_lite?
      # Tentar de novo reusa a MESMA mensagem: redispara o webhook para a
      # ponte (message_created, com reply_context) e abre novo prazo de
      # confirmação. Sem duplicar conversa nem bolha.
      redeliver_to_bridge(message)
      Messages::BridgeDeliveryTimeoutJob.set(wait: Messages::BridgeDeliveryTimeoutJob::TIMEOUT).perform_later(message.id)
    else
      ::SendReplyJob.perform_later(message.id)
    end
  rescue StandardError => e
    render_could_not_create_error(e.message)
  end

  def translate
    return head :ok if already_translated_content_available?

    translated_content = Integrations::GoogleTranslate::ProcessorService.new(
      message: message,
      target_language: permitted_params[:target_language]
    ).perform

    if translated_content.present?
      translations = {}
      translations[permitted_params[:target_language]] = translated_content
      translations = message.translations.merge!(translations) if message.translations.present?
      message.update!(translations: translations)
    end

    render json: { content: translated_content }
  rescue Google::Cloud::Error => e
    # `details` carries the clean human message; `message` includes gRPC debug noise
    render_could_not_create_error(e.details.presence || e.message)
  end

  def reaction
    emoji = permitted_params[:emoji].to_s.strip
    return render json: { error: 'Emoji is required' }, status: :unprocessable_entity if emoji.blank?

    unless @conversation.inbox.whatsapp?
      return render json: { error: 'Reactions are only supported for WhatsApp inboxes' },
                    status: :unprocessable_entity
    end
    return render json: { error: 'Message source id is missing' }, status: :unprocessable_entity if message.source_id.blank?

    reaction_sent = Whatsapp::SendReactionService.new(message: message, emoji: emoji).perform
    return render json: { error: 'Could not send reaction' }, status: :unprocessable_entity unless reaction_sent

    updated_attributes = (message.content_attributes || {}).merge(reaction: { emoji: emoji })
    message.update!(content_attributes: updated_attributes)
    @message = message
  end

  private

  # Conversa antiga sem identificador do TikTok não recebe resposta:
  # sem @/id/chat id não é seguro adivinhar o destinatário, e nada é
  # entregue à ponte. Nota privada continua livre (nunca vai ao TikTok).
  def tiktok_reply_without_identifier?
    return false unless @conversation.inbox&.tiktok_lite?

    !::Conversations::TiktokOrigin.from(@conversation).identified?
  end

  def render_tiktok_without_identifier
    Rails.logger.warn("[TiktokIngressGuard] resposta bloqueada conversation_id=#{@conversation.id} motivo=missing_tiktok_identifier")
    render json: { error: 'Esta conversa não tem identificador do TikTok (@, id ou chat id), então não é seguro responder. ' \
                          'Aguarde a pessoa mandar uma DM identificada.' },
           status: :unprocessable_entity
  end

  def redeliver_to_bridge(message)
    channel = message.inbox.channel
    return if channel.webhook_url.blank?

    payload = message.webhook_data.merge(event: 'message_created')
    WebhookJob.perform_later(channel.webhook_url, payload, :api_inbox_webhook, secret: channel.secret)
  end

  def message
    @message ||= @conversation.messages.find(permitted_params[:id])
  end

  def message_finder
    @message_finder ||= MessageFinder.new(@conversation, params)
  end

  def permitted_params
    params.permit(:id, :target_language, :status, :external_error, :emoji, :content)
  end

  def already_translated_content_available?
    message.translations.present? && message.translations[permitted_params[:target_language]].present?
  end

  def retry_content_attributes
    return {} unless message.content_attributes&.dig('whatsapp_interactive', 'type') == 'payment_request'

    { 'whatsapp_interactive' => { 'type' => 'payment_request' } }
  end

  # API inbox check
  def ensure_api_inbox
    # Only API inboxes can update messages
    render json: { error: 'Message status update is only allowed for API inboxes' }, status: :forbidden unless @conversation.inbox.api?
  end
end
