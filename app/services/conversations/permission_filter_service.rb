class Conversations::PermissionFilterService
  attr_reader :conversations, :user, :account

  def initialize(conversations, user, account)
    @conversations = conversations
    @user = user
    @account = account
  end

  def perform
    base_scope = conversations.reorder(nil)
    return base_scope if user_role == 'administrator'

    accessible_conversations(base_scope)
  end

  private

  def accessible_conversations(base_scope = conversations.reorder(nil))
    internal_inbox_ids = user.inboxes.where(account_id: account.id, channel_type: 'Channel::Internal').pluck(:id)

    internal_access_ids = Conversation
                          .joins(:inbox)
                          .where(inboxes: { id: internal_inbox_ids }, account_id: account.id)
                          .distinct
                          .pluck(:id)

    internal_participant_ids = Conversation
                               .joins(:inbox, :conversation_participants)
                               .where(inboxes: { channel_type: 'Channel::Internal' },
                                      conversation_participants: { user_id: user.id },
                                      account_id: account.id)
                               .distinct
                               .pluck(:id)

    inbox_access_ids = Conversation
                       .joins(:inbox)
                       .where.not(inboxes: { channel_type: 'Channel::Internal' })
                       .where(account_id: account.id)
                       .where(inbox: user.inboxes.where(account_id: account.id))
                       .distinct
                       .pluck(:id)

    team_access_ids = Conversation
                      .where(account_id: account.id, team_id: user.teams.where(account_id: account.id).select(:id))
                      .distinct
                      .pluck(:id)

    allowed_ids = (internal_access_ids + internal_participant_ids + inbox_access_ids + team_access_ids).uniq
    return base_scope.none if allowed_ids.empty?

    apply_conversation_visibility(exclude_blocked_phones(base_scope.where(id: allowed_ids)))
  end

  # Permissões do atendente: quais conversas ele vê. Vale aqui, no
  # servidor, para lista, kanban de conversas (Leads), busca e
  # contadores de não lidas enxergarem o mesmo recorte. Sem
  # configuração salva (ou administradora), nada muda.
  def apply_conversation_visibility(scope)
    case account_user&.conversation_visibility
    when 'mine'
      scope.where(assignee_id: user.id)
    when 'mine_and_unassigned'
      scope.where(assignee_id: [nil, user.id])
    else
      scope
    end
  end

  # Números sem acesso (permissões do atendente): a conversa some da
  # lista, do Leads, da busca e dos contadores, porque todos passam
  # por aqui.
  def exclude_blocked_phones(scope)
    blocked_ids = account_user&.blocked_contact_ids
    return scope if blocked_ids.blank?

    scope.where.not(contact_id: blocked_ids)
  end

  def account_user
    @account_user ||= AccountUser.find_by(account_id: account.id, user_id: user.id)
  end

  def user_role
    account_user&.role
  end
end

Conversations::PermissionFilterService.prepend_mod_with('Conversations::PermissionFilterService')
