class Api::V1::Accounts::DealsController < Api::V1::Accounts::BaseController
  before_action :current_account
  before_action :fetch_deal, except: [:index, :create, :export, :import_template, :import, :ltv, :metrics]
  before_action :check_authorization
  before_action :resolve_conversation_id, only: [:create, :update]

  def index
    if params[:paginated].present?
      # Quadro/lista de negócios: 15 por etapa, totais reais por etapa.
      page = Kanban::DealBoardPage.new(deals_scope, params).perform
      @deals = page[:deals]
      @stage_totals = page[:stage_totals]
      @per_stage = page[:per_stage]
    else
      @deals = deals_scope
    end
  end

  # LTV: os clientes com maior valor ganho (soma dos negócios com status
  # ganho por contato). Relatório simples, sem filtro de funil.
  def ltv
    @customer_ltv = Deal.lifetime_value_by_contact(Current.account, limit: 20, assignee_id: deal_visibility_assignee_id)
  end

  # Métricas de conversão do funil (Relatórios): conversão por etapa,
  # ganhos x perdidos e valor no período, tempo de primeira resposta e
  # ranking de atendente, com comparação com o período anterior.
  # Agregado no servidor; ver Kanban::DealMetrics.
  def metrics
    render json: Kanban::DealMetrics.new(
      account: Current.account,
      pipeline_id: params[:pipeline_id],
      days: params[:days]
    ).perform
  end

  # Exporta todos os negócios do funil (não só os carregados na tela), com
  # os mesmos filtros da listagem.
  def export
    csv = Kanban::DealCsvExporter.new(deals_scope, export_custom_field_definitions).generate
    send_data csv, filename: export_filename, type: 'text/csv; charset=utf-8', disposition: 'attachment'
  end

  # Modelo de planilha para importar: cabeçalhos do funil e uma linha de
  # exemplo, no mesmo formato que a importação aceita.
  def import_template
    return render json: { message: 'Pipeline not found' }, status: :unprocessable_entity if params[:pipeline_id].blank?

    pipeline = Current.account.pipelines.find(params[:pipeline_id])
    csv = Kanban::DealCsvExporter.template(pipeline)
    send_data csv, filename: "modelo-importacao-negocios-#{pipeline.name.parameterize}.csv",
                  type: 'text/csv; charset=utf-8', disposition: 'attachment'
  end

  def import
    file = params[:file]
    return render json: { message: 'Selecione um arquivo CSV.' }, status: :unprocessable_entity if file.blank?
    return render json: { message: 'Pipeline not found' }, status: :unprocessable_entity if params[:pipeline_id].blank?
    return render json: { message: 'Stage not found' }, status: :unprocessable_entity if params[:stage_id].blank?

    pipeline = Current.account.pipelines.find(params[:pipeline_id])
    stage = pipeline.stages.find(params[:stage_id])
    creator = Current.user if Current.user.is_a?(User)
    result = Kanban::DealCsvImporter.new(account: Current.account, pipeline: pipeline, stage: stage, creator: creator).import(file)
    render json: { imported: result.imported, failed: result.failed.map { |failure| { row: failure.row, error: failure.error } } }
  end

  def show; end

  def create
    @deal = Current.account.deals.new(permitted_params)
    @deal.creator = Current.user if Current.user.is_a?(User)
    save_deal_with_links(@deal)
  end

  def update
    @deal.assign_attributes(permitted_params)
    save_deal_with_links(@deal)
  end

  def mark_as_won
    @deal.mark_as_won!
  end

  def mark_as_lost
    @deal.mark_as_lost!(params[:lost_reason].to_s)
  end

  def destroy
    @deal.destroy!
    head :ok
  end

  private

  # Mesmos filtros da listagem; a exportação usa o mesmo escopo para trazer
  # todos os negócios do funil, não só os carregados na tela.
  def deals_scope
    deals = Current.account.deals.includes(:contact, :stage, :pipeline, :creator, :assignee, :participants, :additional_contacts, :events, deal_products: :product, conversation: { inbox: :channel })
    # Permissões do atendente: "só os meus" recorta no servidor (principal
    # ou participante), e a exportação usa este mesmo escopo.
    deals = deals.visible_to_user(Current.user) if Current.account_user&.deal_visibility == 'mine'
    # Números sem acesso: negócio do contato bloqueado some do quadro,
    # da lista e da exportação (mesmo escopo).
    blocked_ids = Current.account_user&.blocked_contact_ids
    deals = deals.where.not(contact_id: blocked_ids) if blocked_ids.present?
    deals = deals.where(pipeline_id: params[:pipeline_id]) if params[:pipeline_id].present?
    deals = deals.where(stage_id: params[:stage_id]) if params[:stage_id].present?
    deals = deals.where(status: params[:status]) if params[:status].present?
    deals = deals.where(source: params[:source]) if params[:source].present?
    deals = deals.where(contact_type: params[:contact_type]) if params[:contact_type].present?
    deals = deals.where(contact_id: params[:contact_id]) if params[:contact_id].present?
    deals = deals.where(conversation_id: params[:conversation_id]) if params[:conversation_id].present?
    deals = apply_board_filters(deals)
    deals.order(:stage_id, :position, :id)
  end

  # Busca e filtros do quadro/lista, recortados no servidor para a
  # paginação por etapa trazer só o que bate (antes era tudo na tela,
  # com o funil inteiro carregado).
  def apply_board_filters(deals)
    if params[:q].present?
      query = "%#{params[:q]}%"
      deals = deals.left_joins(:contact)
                   .where('deals.name ILIKE :query OR contacts.name ILIKE :query', query: query)
    end
    if params[:period_start].present?
      # Período pela data que importa: ganho, perda ou criação.
      deals = deals.where(
        "(CASE deals.status WHEN 'won' THEN deals.won_at WHEN 'lost' THEN deals.lost_at ELSE deals.created_at END) >= ?",
        Time.zone.parse(params[:period_start].to_s)
      )
    end
    deals = deals.where(amount_in_cents: params[:filter_amount_cents].to_i) if params[:filter_amount_cents].present?
    deals = deals.where(priority_level: params[:filter_priority]) if params[:filter_priority].present?
    deals = filter_by_assignee(deals) if params[:filter_assignee].present?
    deals = filter_by_contact_name(deals) if params[:filter_contact].present?
    if params[:filter_created_from].present? && params[:filter_created_to].present?
      deals = deals.where(created_at: Time.zone.parse(params[:filter_created_from].to_s)...Time.zone.parse(params[:filter_created_to].to_s))
    end
    deals = filter_by_custom_field(deals) if params[:filter_custom_id].present? && params[:filter_custom_value].present?
    deals
  end

  # Responsável principal ou participante; 'none' é sem ninguém.
  def filter_by_assignee(deals)
    if params[:filter_assignee] == 'none'
      deals.where(assignee_id: nil)
           .where.not(id: DealParticipant.select(:deal_id))
    else
      user_id = params[:filter_assignee].to_i
      deals.where(
        'deals.assignee_id = :user_id OR deals.id IN (SELECT deal_id FROM deal_participants WHERE user_id = :user_id)',
        user_id: user_id
      )
    end
  end

  # Nome do contato principal ou de um adicional.
  def filter_by_contact_name(deals)
    query = "%#{params[:filter_contact]}%"
    deals.left_joins(:contact)
         .where(
           'contacts.name ILIKE :query OR deals.id IN ' \
           '(SELECT deal_contacts.deal_id FROM deal_contacts ' \
           'JOIN contacts additional ON additional.id = deal_contacts.contact_id ' \
           'WHERE additional.name ILIKE :query)',
           query: query
         )
  end

  def filter_by_custom_field(deals)
    key = params[:filter_custom_id].to_s
    value = params[:filter_custom_value].to_s
    case params[:filter_custom_type]
    when 'number', 'currency'
      # Compara em centavos, igual à tela: "29,90" acha 29.9 gravado.
      cents = (value.to_f * 100).round
      deals.where(
        "deals.custom_attributes ->> :key ~ '^-?[0-9]+(\\.[0-9]+)?$' " \
        'AND ROUND((deals.custom_attributes ->> :key)::numeric * 100) = :cents',
        key: key, cents: cents
      )
    when 'select', 'date'
      deals.where('LEFT(deals.custom_attributes ->> :key, :length) = :value',
                  key: key, length: value.length, value: value)
    else
      deals.where('deals.custom_attributes ->> :key ILIKE :query', key: key, query: "%#{value}%")
    end
  end

  def export_custom_field_definitions
    return [] if params[:pipeline_id].blank?

    Current.account.deal_custom_field_definitions.where(pipeline_id: params[:pipeline_id]).ordered
  end

  def export_filename
    pipeline = Current.account.pipelines.find_by(id: params[:pipeline_id]) if params[:pipeline_id].present?
    "negocios-#{(pipeline&.name || 'funil').parameterize}-#{Date.current.iso8601}.csv"
  end

  def fetch_deal
    @deal = Current.account.deals.find(params[:id])
    # Quem só vê os próprios negócios não abre nem mexe no negócio de
    # outro atendente nem pelo link direto.
    return unless Current.account_user&.deal_visibility == 'mine'
    return if @deal.assignee_id == Current.user.id
    return if @deal.participants.exists?(id: Current.user.id)

    raise ActiveRecord::RecordNotFound
  end

  def deal_visibility_assignee_id
    Current.user.id if Current.account_user&.deal_visibility == 'mine'
  end

  # A tela manda o número da conversa que aparece na URL (display_id), e não
  # o id interno. O negócio guarda o id interno, então traduz aqui dentro da
  # conta antes de salvar. Sem isso, o id 680 da URL apontava para outra
  # conversa (de outra conta) e a validação recusava o negócio com 422.
  def resolve_conversation_id
    deal_params = params[:deal]
    return unless deal_params.is_a?(ActionController::Parameters)

    value = deal_params[:conversation_id]
    return if value.blank?

    conversation = Current.account.conversations.find_by(display_id: value)
    if conversation
      deal_params[:conversation_id] = conversation.id
    else
      render json: { message: 'Conversation not found' }, status: :unprocessable_entity
    end
  end

  # Participantes e contatos adicionais vão junto no mesmo salvamento:
  # se algum id não for da conta, nada é gravado. Sem o campo no
  # payload, os vínculos atuais ficam como estão.
  def save_deal_with_links(deal)
    participant_ids = params.dig(:deal, :participant_ids)
    additional_contact_ids = params.dig(:deal, :additional_contact_ids)
    Deal.transaction do
      deal.save!
      sync_participants(deal, participant_ids) unless participant_ids.nil?
      sync_additional_contacts(deal, additional_contact_ids) unless additional_contact_ids.nil?
    end
  end

  def sync_participants(deal, participant_ids)
    ids = Array(participant_ids).reject(&:blank?).map(&:to_i).uniq - [deal.assignee_id]
    users = Current.account.users.where(id: ids)
    if users.size != ids.size
      raise ActiveRecord::RecordInvalid, deal.tap { |d| d.errors.add(:participants, 'must belong to the account') }
    end

    deal.participants = users
  end

  def sync_additional_contacts(deal, additional_contact_ids)
    ids = Array(additional_contact_ids).reject(&:blank?).map(&:to_i).uniq - [deal.contact_id]
    contacts = Current.account.contacts.where(id: ids)
    if contacts.size != ids.size
      raise ActiveRecord::RecordInvalid, deal.tap { |d| d.errors.add(:additional_contacts, 'must belong to the account') }
    end

    deal.additional_contacts = contacts
  end

  def permitted_params
    params.require(:deal).permit(
      :name, :status, :priority_level, :position, :amount_in_cents,
      :lost_reason, :stage_id, :pipeline_id, :contact_id,
      :conversation_id, :assignee_id, :expected_close_at,
      :source, :contact_type, :company_name, :value_mode, custom_attributes: {}
    )
  end
end
