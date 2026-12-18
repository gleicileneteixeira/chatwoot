class Api::V1::Accounts::AgentPermissionProfilesController < Api::V1::Accounts::BaseController
  before_action :check_admin_authorization?
  before_action :profile, only: [:update, :destroy]

  # Perfis editáveis de permissão (ex.: Vendedor). Os fixos
  # Administrador e Usuário não moram no banco: Administrador é o papel
  # que já existe (acesso total) e Usuário é o padrão de hoje (tudo
  # liberado). Aqui só entram os perfis que a administradora cria.
  def index
    render json: { payload: Current.account.agent_permission_profiles.order(:name).map { |item| serialize(item) } }
  end

  def create
    item = Current.account.agent_permission_profiles.create!(name: profile_name, permissions: sanitized_permissions)
    render json: { payload: serialize(item) }
  end

  def update
    profile.update!(name: profile_name, permissions: sanitized_permissions)
    # Quem está neste perfil recebe a edição na hora.
    profile.reapply_to_members
    render json: { payload: serialize(profile) }
  end

  def destroy
    # Excluir o perfil não tira as permissões já aplicadas nos
    # atendentes, só desfaz o vínculo (on_delete: :nullify).
    profile.destroy!
    head :ok
  end

  private

  def profile
    @profile ||= Current.account.agent_permission_profiles.find(params[:id])
  end

  def profile_name
    params[:name].to_s.strip
  end

  def serialize(item)
    {
      id: item.id,
      name: item.name,
      agent_count: item.account_users.count
    }.merge(item.normalized_permissions.symbolize_keys)
  end

  def sanitized_permissions
    tabs = Array(params[:tabs]).map(&:to_s) & AccountUser::AGENT_PERMISSION_TABS
    tabs = AccountUser::AGENT_PERMISSION_TABS if tabs.empty?
    {
      'tabs' => tabs,
      'conversation_visibility' => sanitized_value(params[:conversation_visibility], AccountUser::CONVERSATION_VISIBILITIES),
      'deal_visibility' => sanitized_value(params[:deal_visibility], AccountUser::DEAL_VISIBILITIES),
      'can_delete_deals' => params[:can_delete_deals] == true
    }
  end

  def sanitized_value(value, allowed)
    allowed.include?(value.to_s) ? value.to_s : 'all'
  end
end
