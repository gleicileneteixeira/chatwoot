class Messages::NewMessageNotificationService
  pattr_initialize [:message!]

  def perform
    # Notificação é só de mensagem recebida: saída (chat, celular ou
    # automação) nunca avisa, igual ao sino de notificações.
    return unless message.incoming? && !message.private?

    notify_conversation_assignee
    notify_participating_users
  end

  private

  delegate :conversation, :sender, :account, to: :message

  def notify_conversation_assignee
    return if conversation.assignee == sender

    if conversation.assignee.blank?
      notify_inbox_members
      return
    end
    return if already_notified?(conversation.assignee)

    NotificationBuilder.new(
      notification_type: 'assigned_conversation_new_message',
      user: conversation.assignee,
      account: account,
      primary_actor: message.conversation,
      secondary_actor: message
    ).perform
  end

  # Conversas sem responsável não têm a quem notificar por mensagem; sem isto,
  # depois que a notificação única de criação da conversa era lida, nenhuma
  # mensagem nova do contato voltava a aparecer na lista de notificações.
  # Avisa os membros da caixa de entrada, como na criação da conversa.
  def notify_inbox_members
    return unless message.incoming?

    conversation.inbox.members.each do |member|
      next if member == sender
      next if already_notified?(member)

      NotificationBuilder.new(
        notification_type: 'assigned_conversation_new_message',
        user: member,
        account: account,
        primary_actor: message.conversation,
        secondary_actor: message
      ).perform
    end
  end

  def notify_participating_users
    participating_users = conversation.conversation_participants.map(&:user)
    participating_users -= [sender] if sender.is_a?(User)

    participating_users.uniq.each do |participant|
      next if already_notified?(participant)

      NotificationBuilder.new(
        notification_type: 'participating_conversation_new_message',
        user: participant,
        account: account,
        primary_actor: message.conversation,
        secondary_actor: message
      ).perform
    end
  end

  # The user could already have been notified via a mention or via assignment
  # So we don't need to notify them again
  def already_notified?(user)
    conversation.notifications.exists?(user: user, secondary_actor: message)
  end
end
