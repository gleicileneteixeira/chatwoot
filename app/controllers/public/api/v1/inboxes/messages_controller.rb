class Public::Api::V1::Inboxes::MessagesController < Public::Api::V1::InboxesController
  before_action :set_message, only: [:update]

  def index
    @messages = @conversation.nil? ? [] : message_finder.perform
  end

  def create
    if @conversation.inbox&.tiktok_lite?
      return reject_robot_notice if ::Conversations::TiktokIngressGuard.robot_notice?(permitted_params[:content])

      identified = ::Conversations::TiktokIngressGuard.identifier_present?(
        params[:additional_attributes], @conversation.additional_attributes, @conversation.contact&.additional_attributes
      )
      return reject_without_identifier unless identified
    end
      return reject_comment_without_id if ::Conversations::TiktokIngressGuard.comment_without_id?(params[:additional_attributes], @conversation.additional_attributes)
      return reject_kind_mismatch if ::Conversations::TiktokIngressGuard.kind_mismatch?(@conversation.additional_attributes, params[:additional_attributes])

    @message = @conversation.messages.new(message_params)
    build_attachment
    @message.save!
  end

  def update
    # Confirmação de entrega da ponte (caixa Lite/API): status
    # delivered/read confirma; failed traz o motivo em external_error,
    # que aparece na bolha para a atendente. source_id é o id na ponte.
    if params[:status].present?
      return render json: { error: 'status update is only allowed for outgoing messages' }, status: :unprocessable_entity unless @message.outgoing?
      return render json: { error: 'invalid status' }, status: :unprocessable_entity unless %w[sent delivered read failed].include?(params[:status])

      Messages::StatusUpdateService.new(@message, params[:status], params[:external_error]).perform
      @message.update!(source_id: params[:source_id]) if params[:source_id].present?
      return
    end

    render json: { error: 'You cannot update the CSAT survey after 14 days' }, status: :unprocessable_entity and return if check_csat_locked

    @message.update!(message_update_params)
  rescue StandardError => e
    render json: { error: @contact.errors, message: e.message }.to_json, status: :internal_server_error
  end

  private

  def build_attachment
    return if params[:attachments].blank?

    params[:attachments].each do |uploaded_attachment|
      @message.attachments.new(
        account_id: @message.account_id,
        file_type: helpers.file_type(uploaded_attachment&.content_type),
        file: uploaded_attachment
      )
    end
  end

  def message_finder_params
    {
      filter_internal_messages: true,
      before: params[:before]
    }
  end

  def message_finder
    @message_finder ||= MessageFinder.new(@conversation, message_finder_params)
  end

  def message_update_params
    params.permit(submitted_values: [:name, :title, :value, { csat_survey_response: [:feedback_message, :rating] }])
  end

  def permitted_params
    params.permit(:content, :echo_id,
                  additional_attributes: [:tiktok_kind, :kind, :type, :tiktok_username, :username, :tiktok_user_id, :user_id,
                                          :tiktok_chat_id, :chat_id, :tiktok_conversation_url, :conversation_url, :tiktok_comment_id, :comment_id, :tiktok_video_id,
                                          :video_id, :tiktok_video_title, :video_title, :tiktok_video_url, :video_url, :tiktok_post_id, :post_id, :tiktok_post_url, :post_url,
                                          :tiktok_post_title, :post_title, :tiktok_comment_url, :comment_url,
                                          :tiktok_studio_url, :studio_url])
  end

  def reject_robot_notice
    render json: ::Conversations::TiktokIngressGuard.reject!(
      inbox: @conversation.inbox, reason: 'robot_notice',
      detail: 'Leitura/status do robô não cria mensagem nem conversa.'
    ), status: :unprocessable_entity
  end

  def reject_comment_without_id
    render json: ::Conversations::TiktokIngressGuard.reject!(
      inbox: @conversation.inbox, reason: 'missing_tiktok_comment_id',
      detail: 'Comentário precisa de tiktok_comment_id; sem ele não aceitamos nem misturamos com DM.'
    ), status: :unprocessable_entity
  end

  def reject_kind_mismatch
    render json: ::Conversations::TiktokIngressGuard.reject!(
      inbox: @conversation.inbox, reason: 'tiktok_kind_mismatch',
      detail: 'DM e comentário são conversas separadas: crie/abra a conversa do tipo e comment_id certos.'
    ), status: :unprocessable_entity
  end

  def reject_without_identifier
    render json: ::Conversations::TiktokIngressGuard.reject!(
      inbox: @conversation.inbox, reason: 'missing_tiktok_identifier',
      detail: 'Informe tiktok_username, tiktok_user_id ou tiktok_chat_id; sem identificador não aceitamos a mensagem.'
    ), status: :unprocessable_entity
  end

  def set_message
    @message = @conversation.messages.find(params[:id])
  end

  def message_params
    {
      account_id: @conversation.account_id,
      sender: @contact_inbox.contact,
      content: permitted_params[:content],
      inbox_id: @conversation.inbox_id,
      echo_id: permitted_params[:echo_id],
      message_type: :incoming,
      additional_attributes: permitted_params[:additional_attributes]&.to_h || {}
    }
  end

  def check_csat_locked
    (Time.zone.now.to_date - @message.created_at.to_date).to_i > 14 and @message.content_type == 'input_csat'
  end
end
