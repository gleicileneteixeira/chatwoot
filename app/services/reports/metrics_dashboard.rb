# Painel de métricas simples, no modelo de cartões: uma única busca por
# troca de filtro, agregando no servidor conversas, mensagens, negócios
# e tarefas do período (e do período anterior, para a variação).
class Reports::MetricsDashboard
  def initialize(account:, since:, until_time:, user_id: nil)
    @account = account
    @since = since
    @until = until_time
    @user_id = user_id.presence
    duration = @until - @since
    @previous_since = @since - duration
    @previous_until = @since
  end

  def perform
    {
      period: { since: @since.iso8601, until: @until.iso8601 },
      overview: overview,
      messages_received: messages_received,
      conversations_in_progress: snapshot_with_delta(
        conversations.where(status: %i[open pending]).count,
        conversations.where(created_at: current_range).count,
        conversations.where(created_at: previous_range).count
      ),
      conversations_unanswered: snapshot_with_delta(
        conversations.open.unattended.count,
        conversations.where(created_at: current_range).unattended.count,
        conversations.where(created_at: previous_range).unattended.count
      ),
      response_time: response_time,
      longest_waiting_seconds: longest_waiting_seconds,
      lead_sources: lead_sources,
      deals: deals_metrics,
      tasks: tasks_metrics
    }
  end

  private

  def current_range
    @since...@until
  end

  def previous_range
    @previous_since...@previous_until
  end

  def conversations
    scope = @account.conversations
    @user_id ? scope.where(assignee_id: @user_id) : scope
  end

  def deals
    scope = @account.deals
    @user_id ? scope.where(assignee_id: @user_id) : scope
  end

  def overview
    {
      open: conversations.open.count,
      unattended: conversations.open.unattended.count,
      unassigned: conversations.open.unassigned.count,
      pending: conversations.pending.count
    }
  end

  def messages_received
    current = incoming_messages(current_range)
    previous_total = incoming_messages(previous_range).values.sum { |row| row[:count] }
    total = current.values.sum { |row| row[:count] }
    {
      total: total,
      delta: total - previous_total,
      by_channel: current.values.sort_by { |row| -row[:count] }
    }
  end

  def incoming_messages(range)
    # created_at qualificado: com o join, messages/conversations/inboxes
    # têm a coluna e o Postgres recusa a referência ambígua (erro 500).
    # unscope(:order): Message tem default_scope order(created_at) e o
    # ORDER BY messages.created_at com GROUP BY inboxes quebra no
    # Postgres (PG::GroupingError, erro 500 na tela de métricas).
    scope = Message.unscope(:order).joins(conversation: :inbox)
                   .where(conversations: { account_id: @account.id })
                   .where(message_type: :incoming, private: false)
                   .where(messages: { created_at: range })
    scope = scope.where(conversations: { assignee_id: @user_id }) if @user_id
    scope.group('inboxes.id', 'inboxes.name', 'inboxes.channel_type')
         .count
         .each_with_object({}) do |((inbox_id, name, channel_type), count), result|
      result[inbox_id] = { inbox_id: inbox_id, name: name, channel_type: channel_type, count: count }
    end
  end

  def response_time
    current = average_first_response(current_range)
    previous = average_first_response(previous_range)
    {
      average_seconds: current&.round,
      delta_seconds: current && previous ? (current - previous).round : nil
    }
  end

  def average_first_response(range)
    conversations.where(first_reply_created_at: range)
                 .pick(Arel.sql('AVG(EXTRACT(EPOCH FROM (first_reply_created_at - conversations.created_at)))'))
                 &.to_f
  end

  def longest_waiting_seconds
    oldest = conversations.open.where.not(waiting_since: nil).minimum(:waiting_since)
    oldest ? (Time.current - oldest).round : nil
  end

  def lead_sources
    conversations.where(conversations: { created_at: current_range })
                 .joins(:inbox)
                 .group('inboxes.id', 'inboxes.name', 'inboxes.channel_type')
                 .count
                 .map do |(inbox_id, name, channel_type), count|
      { inbox_id: inbox_id, name: name, channel_type: channel_type, count: count }
    end.sort_by { |row| -row[:count] }
  end

  def deals_metrics
    won = deals.where(won_at: current_range)
    lost = deals.where(lost_at: current_range)
    active = deals.open
    without_tasks = active.where.not(id: planned_task_deal_ids)
    {
      won: period_metric(won.count, deals.where(won_at: previous_range).count, won.sum(:amount_in_cents)),
      lost: period_metric(lost.count, deals.where(lost_at: previous_range).count, lost.sum(:amount_in_cents)),
      active: snapshot_with_delta(
        active.count,
        deals.where(created_at: current_range).count,
        deals.where(created_at: previous_range).count,
        active.sum(:amount_in_cents)
      ),
      without_active_tasks: snapshot_with_delta(
        without_tasks.count,
        without_tasks.where(created_at: current_range).count,
        without_tasks.where(created_at: previous_range).count,
        without_tasks.sum(:amount_in_cents)
      )
    }
  end

  def planned_task_deal_ids
    Event.where(account_id: @account.id, kind: 'activity', done_at: nil, auto_done: false)
         .where.not(scheduled_at: nil)
         .where.not(deal_id: nil)
         .select(:deal_id)
  end

  def tasks_metrics
    current = tasks_scope(current_range)
    {
      total: current.count,
      done: current.where.not(done_at: nil).count,
      delta: current.count - tasks_scope(previous_range).count
    }
  end

  def tasks_scope(range)
    scope = Event.where(account_id: @account.id, kind: 'activity', scheduled_at: range)
    return scope unless @user_id

    # Tarefa não guarda usuário: com filtro, vale o responsável do negócio.
    scope.joins(:deal).where(deals: { assignee_id: @user_id })
  end

  def period_metric(total, previous_total, amount_in_cents)
    { total: total, delta: total - previous_total, amount_in_cents: amount_in_cents.to_i }
  end

  def snapshot_with_delta(total, current_new, previous_new, amount_in_cents = nil)
    result = { total: total, delta: current_new - previous_new }
    result[:amount_in_cents] = amount_in_cents.to_i unless amount_in_cents.nil?
    result
  end
end
