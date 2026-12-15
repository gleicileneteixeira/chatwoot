class ConversationFlowPolicy < ApplicationPolicy
  def index?
    @account_user.administrator?
  end

  def create?
    @account_user.administrator?
  end

  def show?
    @account_user.administrator?
  end

  def update?
    @account_user.administrator?
  end

  def destroy?
    @account_user.administrator?
  end

  def runs?
    @account_user.administrator?
  end

  # Exportar/importar/simular: mesma regra de criar/editar fluxo.
  def export?
    @account_user.administrator?
  end

  def import?
    @account_user.administrator?
  end

  def simulate?
    @account_user.administrator?
  end

  # Chamar fluxo no meio da conversa (igual macro): qualquer
  # atendente da conta lista os fluxos ativos e dispara; criar,
  # editar e excluir continua só administrador.
  def available?
    true
  end

  def execute?
    true
  end
end
