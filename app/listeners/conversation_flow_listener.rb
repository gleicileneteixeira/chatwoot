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

  def contact_created(event)
    contact = event.data[:contact]
    return if contact.blank?

    ConversationFlows::TriggerService.contact_created(contact)
  end

  # deal.task_completed: o Event despacha com deal + task.
  def deal_task_completed(event)
    task = event.data[:task]
    return if task.blank?

    ConversationFlows::TriggerService.task_completed(task)
  end

  def contact_updated(event)
    contact = event.data[:contact]
    return if contact.blank?

    ConversationFlows::TriggerService.contact_updated(contact, event.data[:changed_attributes])
  end

  def deal_updated(event)
    deal = event.data[:deal]
    return if deal.blank?

    ConversationFlows::TriggerService.deal_updated(deal, event.data[:changed_attributes])
  end

  def conversation_updated(event)
    conversation = event.data[:conversation]
    return if conversation.blank?

    ConversationFlows::TriggerService.conversation_updated(conversation, event.data[:changed_attributes])
  end
end
