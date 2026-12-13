# Contato adicional do negócio (opcional). O contato principal continua
# sendo deals.contact — é dele a conversa vinculada e a linha do tempo;
# adicionais são as outras pessoas do mesmo negócio (ex.: cônjuge,
# sócio), só para aparecerem junto no card, na gaveta e no webhook.
class DealContact < ApplicationRecord
  belongs_to :deal
  belongs_to :contact

  validates :contact_id, uniqueness: { scope: :deal_id }
  validate :contact_belongs_to_deal_account
  validate :contact_is_not_primary

  private

  def contact_belongs_to_deal_account
    return if deal.blank? || contact.blank?
    return if contact.account_id == deal.account_id

    errors.add(:contact, 'must belong to the deal account')
  end

  # O principal já aparece como contato do negócio; duplicar como
  # adicional só poluiria o card.
  def contact_is_not_primary
    return if deal.blank? || contact_id.blank?
    return unless deal.contact_id == contact_id

    errors.add(:contact, 'is already the primary contact')
  end
end
