class Public::Api::V1::Inboxes::ContactsController < Public::Api::V1::InboxesController
  before_action :contact_inbox, except: [:create]
  before_action :process_hmac

  def show; end

  def create
    if tiktok_lite_inbox?
      return reject_robot_notice if ::Conversations::TiktokIngressGuard.robot_notice?(params[:name])
      return reject_without_identifier unless ::Conversations::TiktokIngressGuard.identifier_present?(params[:additional_attributes], params)
    end

    source_id = params[:source_id] || SecureRandom.uuid
    @contact_inbox = ::ContactInboxWithContactBuilder.new(
      source_id: source_id,
      inbox: @inbox_channel.inbox,
      contact_attributes: permitted_params.except(:identifier_hash)
    ).perform
  end

  def update
    contact_identify_action = ContactIdentifyAction.new(
      contact: @contact_inbox.contact,
      params: permitted_params.to_h.deep_symbolize_keys.except(:identifier)
    )
    contact_identify_action.perform
    @contact_inbox.reload
  end

  private

  def contact_inbox
    @contact_inbox = @inbox_channel.inbox.contact_inboxes.find_by!(source_id: params[:id])
  end

  def process_hmac
    return if params[:identifier_hash].blank? && !@inbox_channel.hmac_mandatory
    raise StandardError, 'HMAC failed: Invalid Identifier Hash Provided' unless valid_hmac?

    @contact_inbox.update(hmac_verified: true) if @contact_inbox.present?
  end

  def valid_hmac?
    expected_hash = OpenSSL::HMAC.hexdigest(
      'sha256',
      @inbox_channel.hmac_token,
      params[:identifier].to_s
    )
    identifier_hash = params[:identifier_hash].to_s
    return false unless identifier_hash.bytesize == expected_hash.bytesize

    ActiveSupport::SecurityUtils.secure_compare(identifier_hash, expected_hash)
  end

  def permitted_params
    params.permit(:identifier, :identifier_hash, :email, :name, :avatar_url, :phone_number, :bsuid, :whatsapp_username,
                  custom_attributes: {},
                  additional_attributes: [:tiktok_username, :username, :tiktok_user_id, :user_id, :tiktok_chat_id, :chat_id, :tiktok_conversation_url, :conversation_url,
                                          { social_profiles: [:tiktok] }])
  end

  def tiktok_lite_inbox?
    @inbox_channel.inbox&.tiktok_lite?
  end

  def reject_robot_notice
    render json: ::Conversations::TiktokIngressGuard.reject!(
      inbox: @inbox_channel.inbox, reason: 'robot_notice',
      detail: 'Leitura/status do robô não cria contato nem conversa.'
    ), status: :unprocessable_entity
  end

  def reject_without_identifier
    render json: ::Conversations::TiktokIngressGuard.reject!(
      inbox: @inbox_channel.inbox, reason: 'missing_tiktok_identifier',
      detail: 'Informe tiktok_username, tiktok_user_id ou tiktok_chat_id em additional_attributes; sem identificador não criamos contato.'
    ), status: :unprocessable_entity
  end
end
