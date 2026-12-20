class Api::V1::Accounts::ConversationFlowsController < Api::V1::Accounts::BaseController
  before_action :current_account
  before_action :fetch_flow, except: [:index, :create, :available, :import, :simulate]
  before_action :check_authorization

  def index
    @flows = Current.account.conversation_flows.ordered.includes(:steps)
  end

  def show; end

  def create
    @flow = Current.account.conversation_flows.new(permitted_params)
    return render_could_not_create_error(@flow.errors.messages) unless @flow.save
  end

  def update
    @flow.update!(permitted_params)
  end

  def destroy
    @flow.destroy!
    head :ok
  end

  # Histórico de execuções com log visível do que aconteceu.
  def runs
    runs = @flow.runs.order(created_at: :desc).limit(50)
    render json: {
      payload: runs.map do |run|
        {
          id: run.id, status: run.status, created_at: run.created_at, updated_at: run.updated_at,
          conversation_id: run.conversation_id, deal_id: run.deal_id,
          log: Array(run.data['log']), variables: run.data.except('log')
        }
      end
    }
  end

  # Fluxos ativos que dá para chamar na mão nesta conversa (igual
  # macro): qualquer gatilho serve, inclusive o "manual" (só
  # dispara assim). Só nome/gatilho/caixa — nada de token.
  def available
    conversation = fetch_conversation
    flows = Current.account.conversation_flows.active.ordered
    flows = flows.select { |flow| flow.applies_to?(conversation) } if conversation.present?
    render json: {
      payload: flows.map do |flow|
        { id: flow.id, name: flow.name, trigger_type: flow.trigger_type, inbox_id: flow.inbox_id }
      end
    }
  end

  # Chamar o fluxo no meio da conversa. Registro visível: nota
  # privada na conversa + log da execução. Erro também visível:
  # nada de botão girando em silêncio.
  def execute
    conversation = fetch_conversation
    return render_execute_error('conversation_not_found') if conversation.blank?
    return render_execute_error('flow_inactive') unless @flow.active?
    return render_execute_error('flow_other_inbox') unless @flow.applies_to?(conversation)

    executor = ConversationFlows::ExecutorService.new(
      @flow, conversation,
      variables: { 'disparo' => 'manual', 'chamado_por' => Current.user&.name.to_s },
      trigger_label: "manual, chamado por #{Current.user&.name}"
    )
    run = executor.start
    return render_execute_error(executor.blocked_reason.presence || 'execute_failed') if run.blank?

    record_manual_call(conversation, run)
    render json: {
      payload: {
        run_id: run.id, status: run.status, flow_id: @flow.id, flow_name: @flow.name,
        log: Array(run.data['log']).last(5)
      }
    }
  rescue StandardError => e
    Rails.logger.error("ConversationFlow #{@flow&.id} manual execute failed: #{e.message}")
    render_execute_error('execute_failed', e.message)
  end

  # Exportar o fluxo como arquivo portátil, sem token/caixa/ids
  # internos (ver ConversationFlows::PortableFlow).
  def export
    render json: { payload: ConversationFlows::ExporterService.new(@flow).perform }
  end

  # Importar arquivo portátil: cria fluxo inativo com nome único e
  # devolve os avisos do que precisa ser ajustado nesta instalação.
  def import
    result = ConversationFlows::ImporterService.new(account: Current.account, payload: params.to_unsafe_h).perform
    render json: {
      payload: {
        flow: { id: result.flow.id, name: result.flow.name },
        flows: result.flows.map { |flow| { id: flow.id, name: flow.name } },
        warnings: result.warnings
      }
    }
  rescue ConversationFlows::PortableFlow::InvalidInput => e
    render json: { error: 'invalid_flow_file', detail: e.message }, status: :unprocessable_entity
  end

  # Simular/testar em memória: nada é criado nem enviado; o log
  # mostra o que seria feito. Erro de execução vira status failed
  # no payload; entrada inválida é 422 com o motivo.
  def simulate
    raw = params.to_unsafe_h
    result = ConversationFlows::SimulatorService.new(
      flow: raw['flow'].presence || raw,
      replies: raw['replies'],
      variables: raw['variables'],
      contact: raw['contact'],
      timezone: Current.account.reporting_timezone
    ).perform
    render json: { payload: result }
  rescue ConversationFlows::PortableFlow::InvalidInput => e
    render json: { error: 'invalid_simulation', detail: e.message }, status: :unprocessable_entity
  end

  private

  def fetch_conversation
    return if params[:conversation_id].blank?

    Current.account.conversations.find_by(display_id: params[:conversation_id])
  end

  def record_manual_call(conversation, run)
    Messages::MessageBuilder.new(
      Current.user, conversation,
      { content: "Fluxo de automação chamado: #{@flow.name} (por #{Current.user&.name}).",
        private: true,
        content_attributes: { conversation_flow_id: @flow.id, conversation_flow_run_id: run.id } }
    ).perform
  rescue StandardError => e
    Rails.logger.error("ConversationFlow #{@flow.id} manual call note failed: #{e.message}")
  end

  def render_execute_error(code, detail = nil)
    render json: { error: code, detail: detail }, status: :unprocessable_entity
  end

  def fetch_flow
    @flow = Current.account.conversation_flows.find(params[:id])
  end

  def permitted_params
    params.permit(
      :name, :trigger_type, :inbox_id, :active, { trigger_config: {} },
      steps_attributes: [
        :id, :block_type, :position, :_destroy,
        :next_step_id, :true_step_id, :false_step_id,
        { config: {} }
      ]
    )
  end
end
