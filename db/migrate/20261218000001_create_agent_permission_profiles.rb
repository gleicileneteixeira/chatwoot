class CreateAgentPermissionProfiles < ActiveRecord::Migration[7.1]
  def change
    # Perfis de permissão editáveis (ex.: Vendedor, Suporte) criados pela
    # administradora em Configurações > Permissões do atendente. O perfil
    # guarda o conjunto de funções (abas, visibilidades, excluir negócio);
    # aplicar num atendente copia para agent_permissions dele, então a
    # trava que já existe continua valendo sem mudar de lugar.
    create_table :agent_permission_profiles do |t|
      t.references :account, null: false, foreign_key: true
      t.string :name, null: false
      t.jsonb :permissions, default: {}, null: false

      t.timestamps
    end
    add_index :agent_permission_profiles, [:account_id, :name], unique: true

    # Qual perfil está aplicado neste atendente (nulo = permissões
    # ajustadas à mão ou perfil fixo Usuário). Excluir o perfil não
    # apaga as permissões já copiadas, só desfaz o vínculo.
    add_reference :account_users, :agent_permission_profile, foreign_key: { on_delete: :nullify }
  end
end
