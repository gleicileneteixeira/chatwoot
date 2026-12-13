class Api::V1::Accounts::ProductsController < Api::V1::Accounts::BaseController
  before_action :current_account
  before_action :fetch_product, except: [:index, :create]
  before_action :check_authorization

  def index
    @products = Current.account.products.ordered
  end

  def show; end

  def create
    @product = Current.account.products.new(permitted_params)
    @product.save!
  end

  def update
    @product.update!(permitted_params)
  end

  def destroy
    # restrict_with_error: produto vinculado a negócios não pode ser
    # excluído; devolve 422 com o motivo em vez de estourar 500.
    if @product.destroy
      head :ok
    else
      render json: { message: @product.errors.full_messages.to_sentence }, status: :unprocessable_entity
    end
  end

  private

  def fetch_product
    @product = Current.account.products.find(params[:id])
  end

  def permitted_params
    params.require(:product).permit(:name, :description, :amount, :active, :track_stock, :quantity_available, :low_stock_threshold)
  end
end
