class ConversationFlowListener < BaseListener
  def conversation_created(event)
    conversation = event.data[:conversation]
    return if conversation.blank?

    ConversationFlows::TriggerService.conversation_created(conversation)
  end

  def message_created(event)
    message = event.data[:message]
    return if message.blank?

    ConversationFlows::TriggerService.message_created(message)
  end

  def conversation_updated(event)
    conversation = event.data[:conversation]
    return if conversation.blank?

    ConversationFlows::TriggerService.conversation_updated(conversation, event.data[:changed_attributes])
  end
end
