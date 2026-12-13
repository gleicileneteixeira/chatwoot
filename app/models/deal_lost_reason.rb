# Motivo de perda configurável por conta. O negócio guarda o texto do
# motivo (deals.lost_reason), então desativar/excluir um cadastro não
# apaga o histórico nem quebra o placar de motivos do relatório.
class DealLostReason < ApplicationRecord
  DEFAULT_NAMES = [
    'Não aprovado', 'Desistiu', 'Fechou com outro banco',
    'Sem margem', 'Documento incompleto'
  ].freeze

  belongs_to :account

  validates :name, presence: true, uniqueness: { scope: :account_id, case_sensitive: false }

  scope :ordered, -> { order(:position, :id) }
  scope :active, -> { where(active: true) }

  before_validation :assign_position, on: :create

  # Conta nova (ou anterior à migration) ganha os motivos padrão na
  # primeira leitura, igual à lista fixa que existia antes.
  def self.ensure_defaults!(account)
    return if account.deal_lost_reasons.exists?

    DEFAULT_NAMES.each_with_index do |name, index|
      account.deal_lost_reasons.create!(name: name, position: index + 1)
    end
  end

  private

  def assign_position
    return if position.to_i.positive? || account.blank?

    self.position = (account.deal_lost_reasons.maximum(:position) || 0) + 1
  end
end
