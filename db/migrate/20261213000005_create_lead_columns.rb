# frozen_string_literal: true

class CreateLeadColumns < ActiveRecord::Migration[7.1]
  # Colunas livres do kanban de Leads: além de Aberto/Pendente/
  # Resolvido, a conta cria as suas (ex.: Aguardando retorno). A
  # conversa marcada numa coluna personalizada guarda o
  # lead_column_id sem mudar o status dela. A ordem do quadro
  # inteiro (fixas + personalizadas misturadas) fica em
  # accounts.leads_board_order, lista de chaves: 'open', 'pending',
  # 'resolved' e 'custom:<id>'.
  def change
    create_table :lead_columns do |t|
      t.references :account, null: false, foreign_key: true
      t.string :name, null: false
      t.string :color, null: false, default: '#8b5cf6'
      t.integer :position, null: false, default: 0
      t.timestamps
    end
    add_index :lead_columns, %i[account_id position]
    add_index :lead_columns, 'account_id, lower(name)',
              unique: true, name: 'index_lead_columns_on_account_and_name'

    add_reference :conversations, :lead_column, foreign_key: true, index: true
    add_column :accounts, :leads_board_order, :jsonb, null: false, default: []
  end
end
