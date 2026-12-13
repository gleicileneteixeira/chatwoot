class AiRescueConfigPolicy < ApplicationPolicy
  def index? = @account_user.administrator?
  def create? = @account_user.administrator?
  def update? = @account_user.administrator?
  def destroy? = @account_user.administrator?
  def upload_document? = @account_user.administrator?
  def add_sheets? = @account_user.administrator?
  def refresh_document? = @account_user.administrator?
  def destroy_document? = @account_user.administrator?
  def logs? = @account_user.administrator?
end
