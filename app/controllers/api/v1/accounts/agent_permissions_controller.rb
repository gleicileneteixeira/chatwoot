class Api::V1::Accounts::AgentPermissionsController < Api::V1::Accounts::BaseController
  before_action :check_admin_authorization?

  # Tela Configurações > Permissões do atendente. Só administradora lê
  # e salva. As caixas de entrada reaproveitam os membros da caixa que
  # já existem (inbox_members): nada de guardar a mesma coisa em dois
  # lugares.
  def index
    render json: { payload: account_users.map { |account_user| serialize(account_user) } }
  end

  def update
    account_user = Current.account.account_users.find_by!(user_id: params[:id])
    # Administradora nunca é restringida (nem por engano nesta tela).
    return render json: { payload: serialize(account_user) } if account_user.administrator?

    if params[:agent_permission_profile_id].present?
      # Aplicar perfil: copia as funções dele e mantém números sem
      # acesso e caixas pessoais do atendente.
      profile = Current.account.agent_permission_profiles.find(params[:agent_permission_profile_id])
      profile.apply_to(account_user)
      account_user.update!(agent_permissions: account_user.agent_permissions.merge('blocked_phones' => sanitized_blocked_phones))
    else
      # Ajuste à mão desfaz o vínculo com o perfil, para a tela não
      # dizer que ele está num perfil que já não bate com as pílulas.
      account_user.update!(agent_permissions: sanitized_permissions, agent_permission_profile: nil)
    end
    sync_inbox_memberships(account_user) if params.key?(:inbox_ids)
    render json: { payload: serialize(account_user) }
  end

  private

  def account_users
    Current.account.account_users.includes(user: { avatar_attachment: [:blob] }).order(:id)
  end

  def serialize(account_user)
    {
      user_id: account_user.user_id,
      name: account_user.user.name,
      email: account_user.user.email,
      avatar_url: account_user.user.avatar_url,
      role: account_user.role,
      tabs: account_user.allowed_tabs,
      conversation_visibility: account_user.conversation_visibility,
      deal_visibility: account_user.deal_visibility,
      can_delete_deals: account_user.can_delete_deals?,
      blocked_phones: account_user.blocked_phones,
      agent_permission_profile_id: account_user.agent_permission_profile_id,
      inbox_ids: inbox_ids_for(account_user)
    }
  end

  def inbox_ids_for(account_user)
    return Current.account.inboxes.pluck(:id) if account_user.administrator?

    account_user.user.inboxes.where(account_id: Current.account.id).pluck(:id)
  end

  def sanitized_permissions
    tabs = Array(params[:tabs]).map(&:to_s) & AccountUser::AGENT_PERMISSION_TABS
    # Sem nenhuma aba o atendente ficaria sem tela para onde ir.
    tabs = AccountUser::AGENT_PERMISSION_TABS if tabs.empty?
    {
      'tabs' => tabs,
      'conversation_visibility' => sanitized_value(params[:conversation_visibility], AccountUser::CONVERSATION_VISIBILITIES),
      'deal_visibility' => sanitized_value(params[:deal_visibility], AccountUser::DEAL_VISIBILITIES),
      'can_delete_deals' => params[:can_delete_deals] == true,
      'blocked_phones' => sanitized_blocked_phones
    }
  end

  # Aceita lista ou texto com um número por linha/vírgula, com ou sem
  # máscara/DDI. Guarda só dígitos, sem repetir, no máximo 200.
  def sanitized_blocked_phones
    raw = params[:blocked_phones]
    list = raw.is_a?(Array) ? raw : raw.to_s.split(/[\n,;]+/)
    list.map { |phone| AccountUser.normalize_phone(phone) }.reject { |digits| digits.length < 8 }.uniq.first(200)
  end

  def sanitized_value(value, allowed)
    allowed.include?(value.to_s) ? value.to_s : 'all'
  end

  # Marca/desmarca o atendente como membro das caixas escolhidas,
  # usando o mesmo mecanismo que já trava a conversa no servidor.
  def sync_inbox_memberships(account_user)
    desired_ids = Array(params[:inbox_ids]).map(&:to_i) & Current.account.inboxes.pluck(:id)
    current_ids = inbox_ids_for(account_user)

    Current.account.inboxes.where(id: desired_ids - current_ids).find_each do |inbox|
      inbox.add_members([account_user.user_id])
    end
    Current.account.inboxes.where(id: current_ids - desired_ids).find_each do |inbox|
      inbox.remove_members([account_user.user_id])
    end
  end
end
