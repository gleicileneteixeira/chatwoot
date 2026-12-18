class NotificationFinder
  attr_reader :current_user, :current_account, :params

  RESULTS_PER_PAGE = 15

  def initialize(current_user, current_account, params = {})
    @current_user = current_user
    @current_account = current_account
    @params = params
    set_up
  end

  def notifications
    @notifications.page(current_page).per(RESULTS_PER_PAGE).order(last_activity_at: sort_order)
  end

  def unread_count
    if type_included?('read')
      # If we're including read notifications, filter to unread
      @notifications.where(read_at: nil).count
    else
      # Already filtered to unread notifications, just count
      @notifications.count
    end
  end

  def count
    @notifications.count
  end

  private

  def set_up
    find_all_notifications
    filter_snoozed_notifications
    filter_read_notifications
    filter_unanswered_conversations
    filter_blocked_phones
  end

  def find_all_notifications
    @notifications = current_user.notifications.where(account_id: @current_account.id)
  end

  def filter_snoozed_notifications
    @notifications = @notifications.where(snoozed_until: nil) unless type_included?('snoozed')
  end

  def filter_read_notifications
    @notifications = @notifications.where(read_at: nil) unless type_included?('read')
  end

  # Na aba de notificações só fica o que ainda espera resposta. Usa o
  # waiting_since da conversa — o mesmo critério da aba "Não atendidas":
  # preenchido enquanto aguarda resposta humana (e na criação da conversa),
  # limpo quando o agente responde ou resolve. Antes era uma varredura na
  # tabela de mensagens para achar a última mensagem real de cada conversa,
  # que deixava a lista lenta e muitas vezes vazia (tempo esgotado).
  # Toda notificação tem uma conversa como ator principal
  # (Notification::PRIMARY_ACTORS = ['Conversation']). O waiting_since tem
  # índice próprio, então a checagem é rápida.
  def filter_unanswered_conversations
    # Avisos do sistema (caixa/agendamento) não têm conversa esperando
    # resposta: ficam no sino até serem lidos.
    system_types = Notification::SYSTEM_TYPES.map { |t| Notification.notification_types[t] }
    @notifications = @notifications.where(
      'notifications.notification_type IN (?) OR EXISTS (SELECT 1 FROM conversations ' \
      'WHERE conversations.id = notifications.primary_actor_id ' \
      'AND conversations.waiting_since IS NOT NULL)', system_types
    )
  end

  # Números sem acesso: notificação de conversa bloqueada não aparece
  # nem conta no sino.
  def filter_blocked_phones
    account_user = @current_account.account_users.find_by(user_id: @current_user.id)
    blocked_ids = account_user&.blocked_contact_ids
    return if blocked_ids.blank?

    @notifications = @notifications.where(
      'notifications.primary_actor_type <> \'Conversation\' OR NOT EXISTS (SELECT 1 FROM conversations WHERE conversations.id = notifications.primary_actor_id ' \
      'AND conversations.contact_id IN (?))', blocked_ids
    )
  end

  def type_included?(type)
    (params[:includes] || []).include?(type)
  end

  def current_page
    params[:page] || 1
  end

  def sort_order
    params[:sort_order] || :desc
  end
end
