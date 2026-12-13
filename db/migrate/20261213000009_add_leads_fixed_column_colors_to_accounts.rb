# frozen_string_literal: true

class AddLeadsFixedColumnColorsToAccounts < ActiveRecord::Migration[7.1]
  # Cor pastel de cada coluna fixa do kanban de Leads:
  # accounts.leads_fixed_column_colors guarda { 'open' => 'violet' }.
  # Sem nada salvo, vale o padrão colorido de cada coluna.
  def change
    add_column :accounts, :leads_fixed_column_colors, :jsonb, null: false, default: {}
  end
end
