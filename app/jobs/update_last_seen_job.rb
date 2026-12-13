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

    # Só registra quando quem visualizou é diferente da última pessoa
    # registrada: a mesma pessoa abrindo várias vezes seguidas gera um
    # registro só; outra pessoa no meio faz o próximo registro valer.
    last_viewed = conversation.messages
                              .where(message_type: :activity)
                              .where('content LIKE ?', 'Conversa visualizada por %')
                              .order(created_at: :desc, id: :desc)
                              .first
    return if last_viewed&.sender_type == 'User' && last_viewed.sender_id == user.id

    params = {
      message_type: :activity,
      content_type: :text,
      content: "Conversa visualizada por #{user.id} - #{user.name}"
    }
    Messages::MessageBuilder.new(user, conversation, params).perform
  end
end
