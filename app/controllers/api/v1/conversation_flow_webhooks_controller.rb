class Api::V1::ConversationFlowWebhooksController < ApplicationController
  skip_before_action :authenticate_user!, raise: false
  skip_before_action :set_current_user, raise: false

  # Webhook de ENTRADA (136): o banco/sistema de fora avisa e a
  # automação roda — mover card, notificar, mandar mensagem.
  # POST /api/v1/conversation_flows/:id/trigger
  # Header: X-Flow-Token: <token do fluxo> (ou ?token= na URL)
  # Corpo JSON (tudo opcional, identifica por id/telefone/email/CPF):
  # { "event": "pix_pago", "deal_id": 1, "contact_id": 2,
  #   "contact": { "name": "...", "phone": "...", "email": "...", "cpf": "..." },
  #   "message": "texto", "inbox_id": 1, "valor": "100.00" }
  # Campos extras do corpo viram variáveis {{campo}} nos blocos.
  def trigger
    flow = ConversationFlow.find_by(id: params[:id])
    return render json: { error: 'Fluxo não encontrado.' }, status: :not_found if flow.blank?
    return render json: { error: 'Fluxo inativo.' }, status: :unprocessable_entity unless flow.active?
    return render json: { error: 'Token inválido.' }, status: :unauthorized unless valid_token?(flow)

    deal = find_deal(flow)
    contact = deal&.contact || find_contact(flow)
    inbox = flow.inbox || Inbox.find_by(id: params[:inbox_id], account_id: flow.account_id)
    conversation = deal&.conversation || contact&.conversations&.order(:updated_at)&.last
    if conversation.blank? && inbox.present?
      conversation = find_or_create_conversation(flow, inbox, contact)
    end
    if conversation.blank? && deal.blank?
      return render json: { error: 'Não identifiquei contato/negócio. Informe deal_id, contact_id, telefone, email ou CPF, ou escolha uma caixa no fluxo.' },
                    status: :unprocessable_entity
    end

    create_incoming_message(conversation, params[:message].to_s) if conversation.present? && params[:message].present?
    variables = webhook_variables.merge('evento' => params[:event].to_s)
    ConversationFlows::ExecutorService.new(flow, conversation, deal: deal, variables: variables).start
    render json: { ok: true, conversation_id: conversation&.id, deal_id: deal&.id, contact_id: contact&.id }
  rescue StandardError => e
    Rails.logger.error("ConversationFlow webhook trigger failed: #{e.message}")
    render json: { error: 'Não foi possível disparar o fluxo.' }, status: :unprocessable_entity
  end

  private

  def valid_token?(flow)
    token = request.headers['X-Flow-Token'].presence || params[:token].presence
    return false if token.blank? || flow.webhook_token.blank?

    ActiveSupport::SecurityUtils.secure_compare(token, flow.webhook_token)
  end

  def find_deal(flow)
    return flow.account.deals.find_by(id: params[:deal_id]) if params[:deal_id].present?

    contact = find_contact(flow)
    contact&.deals&.open&.order(:updated_at)&.last
  end

  def find_contact(flow)
    account = flow.account
    return account.contacts.find_by(id: params[:contact_id]) if params[:contact_id].present?

    contact_params = params[:contact] || {}
    phone = (contact_params[:phone] || params[:phone]).to_s.strip
    email = (contact_params[:email] || params[:email]).to_s.strip
    cpf = (contact_params[:cpf] || params[:cpf]).to_s.gsub(/\D/, '')
    contact = account.contacts.find_by(phone_number: phone) if phone.present?
    contact ||= account.contacts.find_by(email: email) if email.present?
    if contact.blank? && cpf.present?
      contact = account.contacts.where("regexp_replace(coalesce(custom_attributes->>'cpf',''), '\\D', '', 'g') = ?", cpf).first
    end
    contact
  end

  def webhook_variables
    permitted = params.permit!.to_h.except('controller', 'action', 'id', 'token', 'contact', 'inbox_id', 'message')
    permitted.transform_values { |value| value.is_a?(Hash) || value.is_a?(Array) ? value.to_json : value.to_s }
  end

  def find_or_create_conversation(flow, inbox, contact)
    contact ||= find_or_create_contact(flow.account, params[:contact] || {})
    contact_inbox = ContactInboxBuilder.new(
      contact: contact, inbox: inbox, source_id: contact_source_id(contact)
    ).perform
    ConversationBuilder.new(
      params: ActionController::Parameters.new(inbox_id: inbox.id),
      contact_inbox: contact_inbox
    ).perform
  end

  def find_or_create_contact(account, contact_params)
    phone = contact_params[:phone].to_s.strip
    email = contact_params[:email].to_s.strip
    contact = account.contacts.find_by(phone_number: phone) if phone.present?
    contact ||= account.contacts.find_by(email: email) if email.present?
    return contact if contact.present?

    account.contacts.create!(
      name: contact_params[:name].presence || phone.presence || email.presence || 'Contato webhook',
      phone_number: phone.presence,
      email: email.presence
    )
  end

  def contact_source_id(contact)
    contact.phone_number.presence || contact.email.presence || "flow-webhook-#{contact.id}"
  end

  def create_incoming_message(conversation, content)
    Messages::MessageBuilder.new(
      nil, conversation, { content: content, private: false, message_type: :incoming }
    ).perform
  end
end
