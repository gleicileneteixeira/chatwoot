class DealPolicy < ApplicationPolicy
  def index?
    @account_user.administrator? || @account_user.agent?
  end

  def show?
    return false if @account_user.blocked_contact?(record.contact)

    @account_user.administrator? || @account_user.agent?
  end

  def create?
    @account_user.administrator? || @account_user.agent?
  end

  def update?
    return false if @account_user.blocked_contact?(record.contact)

    @account_user.administrator? || @account_user.agent?
  end

  def mark_as_won?
    @account_user.administrator? || @account_user.agent?
  end

  def mark_as_lost?
    @account_user.administrator? || @account_user.agent?
  end

  def ltv?
    @account_user.administrator? || @account_user.agent?
  end

  def metrics?
    @account_user.administrator? || @account_user.agent?
  end

  def export?
    @account_user.administrator? || @account_user.agent?
  end

  def import_template?
    @account_user.administrator? || @account_user.agent?
  end

  def import?
    @account_user.administrator? || @account_user.agent?
  end

  # Excluir negócio: só administradora, salvo liberação por atendente
  # em Configurações > Permissões do atendente.
  def destroy?
    @account_user.can_delete_deals?
  end
end
