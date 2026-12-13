class Api::V1::Accounts::Deals::TimelineController < Api::V1::Accounts::BaseController
  before_action :current_account
  before_action :fetch_deal
  before_action -> { check_authorization(Deal) }

  # Linha do tempo só deste negócio (nunca mistura com outro negócio do
  # mesmo cliente). Paginação por cursor de data: ?before=<iso8601>.
  def show
    result = Kanban::DealTimeline.new(
      deal: @deal, limit: params[:limit].presence || 50, before: params[:before]
    ).perform
    render json: result
  end

  private

  def fetch_deal
    @deal = Current.account.deals.find(params[:deal_id])
  end
end
