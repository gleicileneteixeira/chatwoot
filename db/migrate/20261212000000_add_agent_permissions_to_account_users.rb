class AddAgentPermissionsToAccountUsers < ActiveRecord::Migration[7.1]
  def change
    # Permissões do atendente escolhidas pela administradora na tela
    # Configurações > Permissões do atendente: abas liberadas, quais
    # conversas ele vê, quais negócios ele vê e se pode excluir negócio.
    # Vazio ({}) = comportamento de hoje (tudo liberado).
    add_column :account_users, :agent_permissions, :jsonb, default: {}, null: false
  end
end
