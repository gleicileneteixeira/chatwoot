class Api::V1::Accounts::SchedulesController < Api::V1::Accounts::BaseController
  before_action :current_account
  before_action -> { check_authorization(Deal) }

  # Painel único de agendamentos: tarefas dos negócios e mensagens
  # agendadas das conversas no mesmo lugar. Filtros: status (pending,
  # overdue ou done) e busca por contato ou negócio/mensagem (q).
  def index
    @deal_tasks = deal_tasks_scope
    @conversation_messages = conversation_messages_scope
  end

  private

  def deal_tasks_scope
    tasks = Current.account.events
                         .where(kind: 'activity')
                         .where.not(scheduled_at: nil)
                         .includes(deal: [:stage, :pipeline, :conversation], contact: {})
    # Permissões do atendente: tarefa de negócio segue "só os meus".
    if Current.account_user&.deal_visibility == 'mine'
      tasks = tasks.joins(:deal)
                   .left_joins(deal: :deal_participants)
                   .where('deals.assignee_id = :uid OR deal_participants.user_id = :uid', uid: Current.user.id)
                   .distinct
    end
    tasks = filter_deal_tasks_by_status(tasks)
    tasks = filter_deal_tasks_by_query(tasks) if params[:q].present?
    tasks.order(scheduled_at: :asc)
  end

  def filter_deal_tasks_by_status(tasks)
    case params[:status]
    when 'overdue'
      tasks.to_do.where('scheduled_at < ?', Time.current)
    when 'done'
      tasks.done
    else
      tasks.to_do.where('scheduled_at >= ?', Time.current)
    end
  end

  def filter_deal_tasks_by_query(tasks)
    query = "%#{params[:q].strip}%"
    tasks.joins(:deal, :contact)
         .where('deals.name ILIKE :q OR contacts.name ILIKE :q', q: query)
  end

  def conversation_messages_scope
    messages = Current.account.scheduled_messages
                              .includes(:conversation, :contact, :sender, items: {})
    # Permissões do atendente: mensagem agendada segue quais conversas
    # ele vê.
    case Current.account_user&.conversation_visibility
    when 'mine'
      messages = messages.joins(:conversation).where(conversations: { assignee_id: Current.user.id })
    when 'mine_and_unassigned'
      messages = messages.joins(:conversation).where(conversations: { assignee_id: [nil, Current.user.id] })
    end
    messages = filter_conversation_messages_by_status(messages)
    messages = filter_conversation_messages_by_query(messages) if params[:q].present?
    messages.order(scheduled_at: :desc).map do |message|
      ScheduledMessages::Serializer.new(message, current_user).as_json
    end
  end

  def filter_conversation_messages_by_status(messages)
    case params[:status]
    when 'overdue'
      messages.scheduled.where('scheduled_at < ?', Time.current)
    when 'done'
      messages.where(status: [:sent, :cancelled, :failed])
    else
      messages.scheduled.where('scheduled_at >= ?', Time.current)
    end
  end

  def filter_conversation_messages_by_query(messages)
    query = "%#{params[:q].strip}%"
    messages.joins(:contact)
            .where('contacts.name ILIKE :q OR scheduled_messages.content ILIKE :q', q: query)
  end
end
