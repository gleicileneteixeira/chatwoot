class Api::V1::Accounts::ConversationFlowsController < Api::V1::Accounts::BaseController
  before_action :current_account
  before_action :fetch_flow, except: [:index, :create]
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

  private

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
