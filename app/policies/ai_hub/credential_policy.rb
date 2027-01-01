# frozen_string_literal: true

class AiHub::CredentialPolicy < ApplicationPolicy
  def index?
    @account_user.administrator?
  end

  def show?
    @account_user.administrator?
  end

  def create?
    @account_user.administrator?
  end

  def update?
    @account_user.administrator?
  end

  def destroy?
    @account_user.administrator?
  end

  def test_connection?
    @account_user.administrator?
  end

  def discover_models?
    @account_user.administrator?
  end

  # Bolinha "Somente IAs gratuitas" (pacote 44): sem este método o Pundit
  # levantava erro e o interruptor nunca salvava.
  def update_settings?
    @account_user.administrator?
  end
end
