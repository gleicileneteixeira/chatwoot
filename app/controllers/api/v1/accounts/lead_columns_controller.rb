class Api::V1::Accounts::LeadColumnsController < Api::V1::Accounts::BaseController
  before_action :current_account
  before_action :fetch_column, except: [:index, :create, :reorder, :hidden, :colors]
  before_action :check_authorization

  def index
    @columns = Current.account.lead_columns.ordered
    @board_order = LeadColumn.board_order(Current.account)
    @hidden_columns = LeadColumn.hidden_fixed_keys(Current.account)
    @fixed_column_colors = LeadColumn.fixed_column_colors(Current.account)
  end

  def show; end

  def create
    @column = Current.account.lead_columns.new(permitted_params)
    @column.save!
    # Coluna nova entra no fim do quadro; ela arrasta para onde quiser.
    Current.account.update!(leads_board_order: LeadColumn.board_order(Current.account))
  end

  def update
    @column.update!(permitted_params)
  end

  def destroy
    @column.destroy!
    Current.account.update!(leads_board_order: LeadColumn.board_order(Current.account))
    head :ok
  end

  # Ordem do quadro inteiro (fixas + personalizadas misturadas):
  # recebe as chaves na ordem desejada e guarda as válidas, com as
  # que faltarem no fim, na ordem natural.
  def reorder
    keys = Array(params[:order]).map(&:to_s)
    valid = LeadColumn::FIXED_KEYS + Current.account.lead_columns.ordered.map(&:board_key)
    order = (keys & valid) + (valid - keys)
    Current.account.update!(leads_board_order: order)
    # position das personalizadas acompanha a ordem do quadro, para
    # qualquer outra leitura sair na mesma sequência.
    Current.account.lead_columns.find_each do |column|
      column.update!(position: order.index(column.board_key) + 1)
    end
    @columns = Current.account.lead_columns.ordered
    @board_order = order
    @hidden_columns = LeadColumn.hidden_fixed_keys(Current.account)
    @fixed_column_colors = LeadColumn.fixed_column_colors(Current.account)
    render :index
  end

  # Ocultar/reexibir colunas fixas: recebe as chaves fixas que devem
  # ficar ocultas e guarda só as conhecidas. Não muda o status de
  # nenhuma conversa; card marcado numa personalizada continua nela.
  def hidden
    keys = Array(params[:hidden]).map(&:to_s) & LeadColumn::FIXED_KEYS
    Current.account.update!(leads_hidden_columns: keys)
    @columns = Current.account.lead_columns.ordered
    @board_order = LeadColumn.board_order(Current.account)
    @hidden_columns = keys
    @fixed_column_colors = LeadColumn.fixed_column_colors(Current.account)
    render :index
  end

  # Cor das colunas fixas: recebe { 'pending' => 'amber', ... } e
  # guarda só chave fixa com cor pastel conhecida, mesclando com o
  # que já estava salvo. Coluna dela mantém a cor escolhida nela.
  def colors
    incoming = params[:colors].is_a?(ActionController::Parameters) ? params[:colors].to_unsafe_h : {}
    valid = incoming.slice(*LeadColumn::FIXED_KEYS)
                    .select { |_key, color| LeadColumn::FIXED_COLORS.include?(color.to_s) }
                    .transform_values(&:to_s)
    Current.account.update!(
      leads_fixed_column_colors: LeadColumn.fixed_column_colors(Current.account).merge(valid)
    )
    @columns = Current.account.lead_columns.ordered
    @board_order = LeadColumn.board_order(Current.account)
    @hidden_columns = LeadColumn.hidden_fixed_keys(Current.account)
    @fixed_column_colors = LeadColumn.fixed_column_colors(Current.account)
    render :index
  end

  private

  def fetch_column
    @column = Current.account.lead_columns.find(params[:id])
  end

  def permitted_params
    params.require(:lead_column).permit(:name, :color, :position)
  end
end
