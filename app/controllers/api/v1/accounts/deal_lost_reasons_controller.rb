class Api::V1::Accounts::DealLostReasonsController < Api::V1::Accounts::BaseController
  before_action :current_account
  before_action :fetch_reason, except: [:index, :create]
  before_action :check_authorization

  def index
    DealLostReason.ensure_defaults!(Current.account)
    @reasons = Current.account.deal_lost_reasons.ordered
    @reasons = @reasons.active if params[:active] == 'true'
  end

  def show; end

  def create
    @reason = Current.account.deal_lost_reasons.new(permitted_params)
    @reason.save!
  end

  def update
    @reason.update!(permitted_params)
  end

  def destroy
    @reason.destroy!
    head :ok
  end

  private

  def fetch_reason
    @reason = Current.account.deal_lost_reasons.find(params[:id])
  end

  def permitted_params
    params.require(:deal_lost_reason).permit(:name, :active, :position)
  end
end
