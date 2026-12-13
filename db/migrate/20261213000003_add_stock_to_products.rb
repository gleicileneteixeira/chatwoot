# frozen_string_literal: true

# Estoque opcional no produto: quem não liga o controle continua como hoje
# (track_stock falso, quantidade nula, vincular não baixa nada).
class AddStockToProducts < ActiveRecord::Migration[7.1]
  def change
    add_column :products, :track_stock, :boolean, null: false, default: false
    add_column :products, :quantity_available, :integer
    add_column :products, :low_stock_threshold, :integer
    # Quanto este vínculo baixou do estoque; é esse valor que volta ao
    # desvincular, mesmo se o controle for desligado depois da vinculação.
    add_column :deal_products, :stock_reserved_quantity, :integer, null: false, default: 0

    add_check_constraint :products, 'quantity_available IS NULL OR quantity_available >= 0',
                         name: 'products_quantity_available_non_negative'
    add_check_constraint :products, 'low_stock_threshold IS NULL OR low_stock_threshold >= 0',
                         name: 'products_low_stock_threshold_non_negative'
    add_check_constraint :deal_products, 'stock_reserved_quantity >= 0',
                         name: 'deal_products_stock_reserved_non_negative'
  end
end
