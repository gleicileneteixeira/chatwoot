class ConversationBuilder
  pattr_initialize [:params!, :contact_inbox!]

  def perform
    look_up_exising_conversation || create_new_conversation
  end

  private

  def look_up_exising_conversation
    return unless @contact_inbox.inbox.lock_to_single_conversation?

    # TikTok: DM e comentário são conversas SEPARADAS mesmo com a caixa
    # travada em conversa única; comentário separa também por comment_id.
    # Sem tipo TikTok, comportamento antigo intacto.
    kind = tiktok_kind(params[:additional_attributes])
    return @contact_inbox.conversations.last if kind.blank?

    comment_id = tiktok_comment_id(params[:additional_attributes])
    @contact_inbox.conversations.reverse.find do |conversation|
      attrs = conversation.additional_attributes || {}
      next false unless tiktok_kind(attrs) == kind
      kind != 'comment' || tiktok_comment_id(attrs) == comment_id
    end
  end

  def tiktok_kind(attrs)
    return nil unless attrs.respond_to?(:to_h)

    hash = attrs.to_h.deep_stringify_keys
    value = (hash['tiktok_kind'] || hash['kind'] || hash['type']).to_s.strip.downcase
    return 'comment' if %w[comment comments comentario comentário].include?(value)
    return 'dm' if %w[dm direct direct_message private privado mensagem].include?(value)

    nil
  end

  def tiktok_comment_id(attrs)
    return nil unless attrs.respond_to?(:to_h)

    hash = attrs.to_h.deep_stringify_keys
    (hash['tiktok_comment_id'] || hash['comment_id']).to_s.strip.presence
  end

  def create_new_conversation
    ::Conversation.create!(conversation_params)
  end

  def conversation_params
    additional_attributes = params[:additional_attributes]&.permit! || {}
    custom_attributes = params[:custom_attributes]&.permit! || {}
    status = params[:status].present? ? { status: params[:status] } : {}

    # TODO: temporary fallback for the old bot status in conversation, we will remove after couple of releases
    # commenting this out to see if there are any errors, if not we can remove this in subsequent releases
    # status = { status: 'pending' } if status[:status] == 'bot'
    {
      account_id: @contact_inbox.inbox.account_id,
      inbox_id: @contact_inbox.inbox_id,
      contact_id: @contact_inbox.contact_id,
      contact_inbox_id: @contact_inbox.id,
      additional_attributes: additional_attributes,
      custom_attributes: custom_attributes,
      snoozed_until: params[:snoozed_until],
      assignee_id: params[:assignee_id],
      team_id: params[:team_id]
    }.merge(status)
  end
end
