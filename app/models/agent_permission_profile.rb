# == Schema Information
#
# Table name: agent_permission_profiles
#
#  id          :bigint           not null, primary key
#  name        :string           not null
#  permissions :jsonb            default({}), not null
#  created_at  :datetime         not null
#  updated_at  :datetime         not null
#  account_id  :bigint           not null
#
# Indexes
#
#  index_agent_permission_profiles_on_account_id           (account_id)
#  index_agent_permission_profiles_on_account_id_and_name  (account_id,name) UNIQUE
#
# Foreign Keys
#
#  fk_rails_...  (account_id => accounts.id)
#

# Perfil de permissão editável (ex.: Vendedor) criado pela administradora.
# Guarda só as funções que o sistema realmente trava nesta tela: abas,
# conversas que vê, negócios que vê e pode excluir negócio. Caixas de
# entrada e números sem acesso continuam pessoais de cada atendente,
# porque são dele, não do cargo.
class AgentPermissionProfile < ApplicationRecord
  belongs_to :account
  has_many :account_users, dependent: :nullify

  validates :name, presence: true, uniqueness: { scope: :account_id }

  # Conjunto normalizado, no mesmo formato de
  # account_users.agent_permissions (sem blocked_phones).
  def normalized_permissions
    tabs = Array(permissions&.dig('tabs')).map(&:to_s) & AccountUser::AGENT_PERMISSION_TABS
    tabs = AccountUser::AGENT_PERMISSION_TABS if tabs.empty?
    {
      'tabs' => tabs,
      'conversation_visibility' => sanitized(permissions&.dig('conversation_visibility'), AccountUser::CONVERSATION_VISIBILITIES),
      'deal_visibility' => sanitized(permissions&.dig('deal_visibility'), AccountUser::DEAL_VISIBILITIES),
      'can_delete_deals' => permissions&.dig('can_delete_deals') == true
    }
  end

  # Aplica no atendente copiando as funções do perfil e mantendo os
  # números sem acesso pessoais dele.
  def apply_to(account_user)
    merged = normalized_permissions.merge(
      'blocked_phones' => Array(account_user.agent_permissions&.dig('blocked_phones'))
    )
    account_user.update!(agent_permissions: merged, agent_permission_profile: self)
  end

  # Editar o perfil vale para todo mundo que está nele.
  def reapply_to_members
    account_users.where.not(role: AccountUser.roles[:administrator]).find_each { |account_user| apply_to(account_user) }
  end

  private

  def sanitized(value, allowed)
    allowed.include?(value.to_s) ? value.to_s : 'all'
  end
end
