# frozen_string_literal: true

class AddLeadsHiddenColumnsToAccounts < ActiveRecord::Migration[7.1]
  # Ocultar (não excluir) colunas fixas do kanban de Leads:
  # accounts.leads_hidden_columns guarda as chaves fixas ocultas
  # ('open', 'pending', 'resolved'). Ocultar não muda o status de
  # nenhuma conversa; a coluna só some do quadro até ser reexibida.
  def change
    add_column :accounts, :leads_hidden_columns, :jsonb, null: false, default: []
  end
end
