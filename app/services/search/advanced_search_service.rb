# Busca avançada global (contatos, negócios e tarefas num lugar só),
# inspirada no Query::AdvancedSearch do CRM de referência, mas escopada
# à conta e à visibilidade de quem busca:
#
# - Contatos: mesma regra da busca existente (Search::ConversationVisibilityService),
#   então contato escondido para atendente continua escondido aqui.
# - Negócios e tarefas: só administrador/atendente (mesma regra do
#   DealPolicy). Quando a conta esconde as conversas dos outros
#   atendentes (hide_all_chats_for_agent), o negócio só aparece para
#   quem responde por ele (responsável, criador sem responsável ou
#   participante — mesma regra de Deal.visible_to_user) e a tarefa
#   segue a visibilidade do negócio dela.
# - Nenhum dado de conversa é devolvido: o resultado leva ao contato,
#   ao kanban/gaveta do negócio ou à gaveta na seção de tarefas.
class Search::AdvancedSearchService
  include Search::AccentInsensitive

  pattr_initialize [:current_user!, :current_account!, :params!]

  TYPES = %w[contacts deals tasks].freeze
  CONTACT_FIELDS = %w[all name email phone].freeze
  DEAL_STATUSES = %w[open won lost].freeze
  TASK_STATUSES = %w[pending overdue done].freeze
  MAX_PER_PAGE = 25

  def perform
    result = {}
    result[:contacts] = filter_contacts if include_type?('contacts')
    result[:deals] = filter_deals if include_type?('deals')
    result[:tasks] = filter_tasks if include_type?('tasks')
    result
  end

  private

  def include_type?(type)
    requested = params[:type].to_s
    requested.blank? || requested == 'all' || requested == type
  end

  def search_query
    @search_query ||= params[:q].to_s.strip
  end

  def like_pattern
    @like_pattern ||= "%#{ActiveRecord::Base.sanitize_sql_like(search_query)}%"
  end

  def search_binds
    { search: like_pattern, search_normalized: normalized_search_pattern(search_query), digits: digits_pattern }
  end

  def page
    [params[:page].to_i, 1].max
  end

  def per_page
    value = params[:per_page].to_i
    value = 15 if value <= 0
    [value, MAX_PER_PAGE].min
  end

  def account_user
    @account_user ||= current_account.account_users.find_by(user: current_user)
  end

  def administrator?
    account_user&.administrator? || false
  end

  # Negócio/tarefa só para quem já pode ver o kanban (DealPolicy).
  def can_see_deals?
    account_user&.administrator? || account_user&.agent? || false
  end

  # Conta que esconde conversa dos outros atendentes também esconde o
  # negócio dos outros: só quem responde por ele enxerga na busca.
  def deal_visibility_restricted?
    !administrator? && current_account.feature_enabled?('hide_all_chats_for_agent')
  end

  def conversation_visibility
    @conversation_visibility ||= Search::ConversationVisibilityService.new(
      current_user: current_user,
      current_account: current_account
    )
  end

  def filter_contacts
    scope = current_account.contacts
    scope = apply_contact_query(scope) if search_query.present?
    scope = conversation_visibility.contacts(scope)
    scope = apply_contact_time_filter(scope)
    scope.resolved_contacts(use_crm_v2: current_account.feature_enabled?('crm_v2'))
         .order_on_last_activity_at('desc')
         .page(page).per(per_page)
  end

  def apply_contact_query(scope)
    case contact_field
    when 'name'
      scope.where(accent_insensitive_condition('contacts.name'), **search_binds)
    when 'email'
      scope.where(accent_insensitive_condition('contacts.email'), **search_binds)
    when 'phone'
      scope.where(phone_condition, **search_binds)
    else
      scope.where(
        "#{accent_insensitive_condition('contacts.name')} OR #{accent_insensitive_condition('contacts.email')} OR " \
        "#{accent_insensitive_condition('contacts.identifier')} OR #{phone_condition}",
        **search_binds
      )
    end
  end

  # Mesmo filtro de período da busca existente (feature advanced_search),
  # para o contato não perder o recorte que já tinha.
  def apply_contact_time_filter(scope)
    return scope unless current_account.feature_enabled?('advanced_search')

    if params[:since].present?
      scope = scope.where('contacts.last_activity_at >= ?', [Time.zone.at(params[:since].to_i), 90.days.ago].max)
    end
    if params[:until].present?
      scope = scope.where('contacts.last_activity_at <= ?', [Time.zone.at(params[:until].to_i), 90.days.from_now].min)
    end
    scope
  end

  def contact_field
    field = params[:contact_field].to_s
    CONTACT_FIELDS.include?(field) ? field : 'all'
  end

  # Telefone com ou sem máscara: "(11) 98765-4321" acha "11987654321".
  def phone_condition
    "contacts.phone_number ILIKE :search OR regexp_replace(COALESCE(contacts.phone_number, ''), '\\D', '', 'g') ILIKE :digits"
  end

  def digits_pattern
    digits = search_query.gsub(/\D/, '')
    digits.present? ? "%#{digits}%" : like_pattern
  end

  def filter_deals
    return Deal.none.page(page).per(per_page) unless can_see_deals?

    scope = current_account.deals.includes(:contact, :pipeline, :stage, :assignee)
    scope = exclude_blocked_contacts(scope)
    scope = apply_deal_visibility(scope) if deal_visibility_restricted?
    scope = apply_deal_query(scope) if search_query.present?
    scope = scope.where(pipeline_id: params[:pipeline_id]) if params[:pipeline_id].present?
    scope = scope.where(stage_id: params[:stage_id]) if params[:stage_id].present?
    scope = scope.where(status: deal_status) if deal_status
    scope = apply_assignee_filter(scope)
    scope.order(updated_at: :desc).page(page).per(per_page)
  end

  def apply_deal_query(scope)
    scope.joins(:contact).where(
      <<~SQL.squish, **search_binds
        #{accent_insensitive_condition('deals.name')} OR #{accent_insensitive_condition('contacts.name')} OR
        #{accent_insensitive_condition('contacts.email')} OR contacts.phone_number ILIKE :search OR
        regexp_replace(COALESCE(contacts.phone_number, ''), '\\D', '', 'g') ILIKE :digits OR
        EXISTS (
          SELECT 1 FROM deal_contacts
          INNER JOIN contacts AS additional_contacts ON additional_contacts.id = deal_contacts.contact_id
          WHERE deal_contacts.deal_id = deals.id AND #{accent_insensitive_condition('additional_contacts.name')}
        )
      SQL
    )
  end

  def deal_status
    status = params[:deal_status].to_s
    DEAL_STATUSES.include?(status) ? status : nil
  end

  # Responsável principal ou participante (mesma regra do filtro do
  # quadro). 'mine' = eu respondo; 'none' = ninguém responde.
  def apply_assignee_filter(scope)
    case params[:assignee_id].to_s
    when ''
      scope
    when 'mine'
      responsible_scope(scope, current_user.id)
    when 'none'
      scope.where(assignee_id: nil)
           .where('NOT EXISTS (SELECT 1 FROM deal_participants WHERE deal_participants.deal_id = deals.id)')
    else
      user_id = params[:assignee_id].to_i
      user_id.positive? ? responsible_scope(scope, user_id) : scope
    end
  end

  def responsible_scope(scope, user_id)
    scope.where(
      <<~SQL.squish, user_id: user_id
        deals.assignee_id = :user_id OR
        (deals.assignee_id IS NULL AND deals.creator_id = :user_id) OR
        EXISTS (
          SELECT 1 FROM deal_participants
          WHERE deal_participants.deal_id = deals.id AND deal_participants.user_id = :user_id
        )
      SQL
    )
  end

  # Números sem acesso: negócio/tarefa do contato bloqueado não
  # aparece na busca.
  def exclude_blocked_contacts(scope)
    blocked_ids = account_user&.blocked_contact_ids
    return scope if blocked_ids.blank?

    scope.where.not(contact_id: blocked_ids)
  end

  def apply_deal_visibility(scope)
    responsible_scope(scope, current_user.id)
  end

  def filter_tasks
    return Event.none.page(page).per(per_page) unless can_see_deals?

    scope = current_account.events
                           .where(kind: 'activity')
                           .where.not(deal_id: nil)
                           .includes(:contact, deal: [:pipeline, :stage, :assignee])
    scope = exclude_blocked_contacts(scope)
    scope = apply_task_visibility(scope) if deal_visibility_restricted?
    scope = apply_task_query(scope) if search_query.present?
    scope = apply_task_status(scope)
    scope = apply_task_due_range(scope)
    scope.reorder(task_order).page(page).per(per_page)
  end

  def apply_task_visibility(scope)
    scope.joins(:deal).where(
      <<~SQL.squish, user_id: current_user.id
        deals.assignee_id = :user_id OR
        (deals.assignee_id IS NULL AND deals.creator_id = :user_id) OR
        EXISTS (
          SELECT 1 FROM deal_participants
          WHERE deal_participants.deal_id = deals.id AND deal_participants.user_id = :user_id
        )
      SQL
    )
  end

  def apply_task_query(scope)
    scope.joins(:deal, :contact).where(
      "#{accent_insensitive_condition('events.title')} OR #{accent_insensitive_condition('events.content')} OR " \
      "#{accent_insensitive_condition('deals.name')} OR #{accent_insensitive_condition('contacts.name')}",
      **search_binds
    )
  end

  def task_status
    status = params[:task_status].to_s
    TASK_STATUSES.include?(status) ? status : nil
  end

  def apply_task_status(scope)
    case task_status
    when 'pending'
      scope.where(done_at: nil).where('events.scheduled_at IS NULL OR events.scheduled_at >= ?', Time.current)
    when 'overdue'
      scope.where(done_at: nil).where('events.scheduled_at < ?', Time.current)
    when 'done'
      scope.where.not(done_at: nil)
    else
      scope
    end
  end

  def apply_task_due_range(scope)
    due_from = parse_date(params[:due_from])
    due_to = parse_date(params[:due_to])
    scope = scope.where('events.scheduled_at >= ?', due_from.beginning_of_day) if due_from
    scope = scope.where('events.scheduled_at <= ?', due_to.end_of_day) if due_to
    scope
  end

  def parse_date(value)
    return nil if value.blank?

    Date.iso8601(value.to_s)
  rescue Date::Error
    nil
  end

  # Pendente/atrasada: vence primeiro quem vence antes (sem data por
  # último). Concluída: a que terminou por último primeiro.
  def task_order
    if task_status == 'done'
      Arel.sql('events.done_at DESC')
    else
      Arel.sql('events.scheduled_at ASC NULLS LAST, events.updated_at DESC')
    end
  end
end
