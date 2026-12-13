# Participante adicional do negócio (opcional). O responsável principal
# continua sendo deals.assignee (ou o criador); participantes são quem
# ela adiciona além dele, para acompanhar e receber avisos junto.
class DealParticipant < ApplicationRecord
  belongs_to :deal
  belongs_to :user

  validates :user_id, uniqueness: { scope: :deal_id }
  validate :user_belongs_to_deal_account
  validate :user_is_not_primary_assignee

  private

  def user_belongs_to_deal_account
    return if deal.blank? || user.blank?
    return if user.accounts.exists?(deal.account_id)

    errors.add(:user, 'must belong to the deal account')
  end

  # O principal já aparece como responsável; duplicar como participante
  # só poluiria o card e dobraria aviso.
  def user_is_not_primary_assignee
    return if deal.blank? || user_id.blank?
    return unless deal.assignee_id == user_id

    errors.add(:user, 'is already the primary assignee')
  end
end
