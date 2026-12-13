class UpdateLastSeenJob < ApplicationJob
  queue_as :default

  def perform(conversation_id, user, agent_last_seen_at)
    conversation = Conversation.find(conversation_id)

    agent_viewed(conversation, user) if conversation.account.feature_enabled?('agent_conversation_viewed')

    read_message(conversation, agent_last_seen_at) if conversation.account.feature_enabled?('read_message')
  end

  private

  def read_message(conversation, agent_last_seen_at)
    messages = conversation.messages.to_read(agent_last_seen_at)
    Rails.logger.debug { "Conversation #{conversation.id} with #{messages.size} message(s) to update status to read" }
    messages.each do |message|
      Rails.logger.debug { "Update message id #{message.id} source #{message.source_id} status to read" }
      message.update(status: :read)
    end
  end

  def agent_viewed(conversation, user)
    return unless conversation.open?

    # Um registro por pessoa até chegar mensagem de verdade nova: abrir de
    # novo sem mensagem nova no meio não cria outro. A conferência é pelo
    # conteúdo porque os registros antigos foram salvos com o contato como
    # remetente (o MessageBuilder só põe o agente em mensagem outgoing),
    # então conferir o remetente nunca batia e cada abertura criava um novo
    # — e o próprio registro contava como não lido, realimentando o loop.
    last_viewed = conversation.messages
                              .where(message_type: :activity)
                              .where('content LIKE ?', "Conversa visualizada por #{user.id} - %")
                              .order(created_at: :desc, id: :desc)
                              .first
    if last_viewed && conversation.messages.chat.where('messages.id > ?', last_viewed.id).none?
      return
    end

    conversation.messages.create!(
      account_id: conversation.account_id,
      inbox_id: conversation.inbox_id,
      message_type: :activity,
      content_type: :text,
      content: "Conversa visualizada por #{user.id} - #{user.name}",
      sender: user
    )
  end
end
