class ConversationPolicy < ApplicationPolicy
  def index?
    true
  end

  def destroy?
    administrator?
  end

  def show?
    return true if administrator? || agent_bot?
    return false if account_user&.blocked_contact?(record.contact)
    return false unless agent_can_view_conversation? || participant_access?

    conversation_visibility_allows?
  end

  private

  def agent_can_view_conversation?
    inbox_access? || team_access?
  end

  def administrator?
    account_user&.administrator?
  end

  def agent_bot?
    user.is_a?(AgentBot)
  end

  def inbox_access?
    user.inboxes.where(account_id: account&.id).exists?(id: record.inbox_id)
  end

  def team_access?
    return false if record.team_id.blank?

    user.teams.where(account_id: account&.id).exists?(id: record.team_id)
  end

  # Permissões do atendente: abrir a conversa direto pelo link segue a
  # mesma regra da lista (só as dele, ou as dele + não atribuídas).
  def conversation_visibility_allows?
    case account_user&.conversation_visibility
    when 'mine'
      assigned_to_user?
    when 'mine_and_unassigned'
      assigned_to_user? || record.assignee_id.nil?
    else
      true
    end
  end

  def assigned_to_user?
    record.assignee_id == user.id
  end

  def participant?
    record.conversation_participants.exists?(user_id: user.id)
  end

  def participant_access?
    return false unless participant?

    record.inbox.internal_chat?
  end
end

ConversationPolicy.prepend_mod_with('ConversationPolicy')
