class Notification::MarkConversationReadService
  # Sem user: baixa para todo mundo (responder pelo celular não tem
  # usuário do Chatwoot como remetente, mas a conversa foi respondida).
  # notification_types/before limitam a baixa: responder só limpa o
  # aviso de espera de resposta criado até a resposta — menção e SLA
  # continuam, e aviso de mensagem mais nova que a resposta também.
  pattr_initialize [:account!, :conversation!, { user: nil, notification_types: nil, before: nil }]

  def perform
    return if user.present? && !user.is_a?(User)

    notifications.find_each do |notification|
      notification.update!(read_at: read_at)
    end
  end

  private

  def notifications
    scope = Notification.where(
      account: account,
      primary_actor: conversation,
      read_at: nil
    )
    scope = scope.where(user: user) if user.present?
    scope = scope.where(notification_type: notification_types) if notification_types.present?
    scope = scope.where(created_at: ..before) if before.present?
    scope
  end

  def read_at
    @read_at ||= Time.current
  end
end
