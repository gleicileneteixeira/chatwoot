class Api::V1::Accounts::Deals::NotesController < Api::V1::Accounts::BaseController
  before_action :current_account
  before_action :fetch_deal
  before_action :fetch_note, except: [:index, :create]
  # controller_name aqui é "notes" e não existe um modelo Note; a
  # autorização usa a policy do DealNote explicitamente.
  before_action -> { check_authorization(DealNote) }

  def index
    @notes = @deal.deal_notes.ordered
  end

  def show; end

  def create
    @note = @deal.deal_notes.new(permitted_params)
    @note.account = Current.account
    @note.user = Current.user
    @note.save!
  end

  def update
    @note.update!(permitted_params)
  end

  def destroy
    @note.destroy!
    head :ok
  end

  private

  def fetch_deal
    @deal = Current.account.deals.find(params[:deal_id])
  end

  def fetch_note
    @note = @deal.deal_notes.find(params[:id])
  end

  def permitted_params
    params.require(:deal_note).permit(:body, attachments: [])
  end
end
