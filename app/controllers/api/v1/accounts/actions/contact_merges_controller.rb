class Api::V1::Accounts::Actions::ContactMergesController < Api::V1::Accounts::BaseController
  before_action :ensure_administrator
  before_action :set_base_contact, only: %i[create preview]
  before_action :set_mergee_contact, only: %i[create preview]

  def create
    contact_merge_action = ContactMergeAction.new(
      account: Current.account,
      base_contact: @base_contact,
      mergee_contact: @mergee_contact
    )
    contact_merge_action.perform
  end

  # Contagens do que vai junto na mesclagem, para a tela de confirmação
  # mostrar antes de executar (a mesclagem é irreversível).
  def preview
    contact_merge_action = ContactMergeAction.new(
      account: Current.account,
      base_contact: @base_contact,
      mergee_contact: @mergee_contact
    )
    render json: contact_merge_action.preview.merge(
      base_contact: { id: @base_contact.id, name: @base_contact.name },
      mergee_contact: { id: @mergee_contact.id, name: @mergee_contact.name }
    )
  end

  private

  # Mesclar apaga o contato duplicado: só administrador da conta.
  def ensure_administrator
    raise Pundit::NotAuthorizedError unless Current.account_user&.administrator?
  end

  def set_base_contact
    @base_contact = contacts.find(params[:base_contact_id])
  end

  def set_mergee_contact
    @mergee_contact = contacts.find(params[:mergee_contact_id])
  end

  def contacts
    @contacts ||= Current.account.contacts
  end
end
