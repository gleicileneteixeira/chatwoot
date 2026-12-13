class Api::V1::Accounts::DealsController < Api::V1::Accounts::BaseController
  before_action :current_account
  before_action :fetch_deal, except: [:index, :create, :export, :import_template, :import, :ltv, :metrics]
  before_action :check_authorization
  before_action :resolve_conversation_id, only: [:create, :update]

  def index
    @deals = deals_scope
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
    @deal.save!
  end

  def update
    @deal.update!(permitted_params)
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
    deals = Current.account.deals.includes(:contact, :stage, :pipeline, :creator, :assignee, :events, deal_products: :product, conversation: { inbox: :channel })
    # Permissões do atendente: "só os meus" recorta no servidor, e a
    # exportação usa este mesmo escopo.
    deals = deals.where(assignee_id: Current.user.id) if Current.account_user&.deal_visibility == 'mine'
    deals = deals.where(pipeline_id: params[:pipeline_id]) if params[:pipeline_id].present?
    deals = deals.where(stage_id: params[:stage_id]) if params[:stage_id].present?
    deals = deals.where(status: params[:status]) if params[:status].present?
    deals = deals.where(source: params[:source]) if params[:source].present?
    deals = deals.where(contact_type: params[:contact_type]) if params[:contact_type].present?
    deals = deals.where(contact_id: params[:contact_id]) if params[:contact_id].present?
    deals = deals.where(conversation_id: params[:conversation_id]) if params[:conversation_id].present?
    deals = deals.where('deals.name ILIKE ?', "%#{params[:q]}%") if params[:q].present?
    deals.order(:stage_id, :position)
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

  def permitted_params
    params.require(:deal).permit(
      :name, :status, :priority_level, :position, :amount_in_cents,
      :lost_reason, :stage_id, :pipeline_id, :contact_id,
      :conversation_id, :assignee_id, :expected_close_at,
      :source, :contact_type, :company_name, :value_mode, custom_attributes: {}
    )
  end
end
