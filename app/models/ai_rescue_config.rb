# IA de resgate: responde a caixa quando ninguém respondeu no tempo
# configurado, usando só o Hub de IA e a base de conhecimento dela.
class AiRescueConfig < ApplicationRecord
  belongs_to :account
  belongs_to :inbox
  has_many :ai_knowledge_documents, dependent: :destroy
  has_many :ai_rescue_logs, dependent: :destroy

  validates :wait_minutes, numericality: { only_integer: true, greater_than_or_equal_to: 1, less_than_or_equal_to: 1440 }
  validates :history_limit, numericality: { only_integer: true, greater_than_or_equal_to: 1, less_than_or_equal_to: 100 }
  validates :inbox_id, uniqueness: { scope: :account_id }
  validate :inbox_belongs_to_account

  scope :enabled, -> { where(enabled: true) }

  private

  def inbox_belongs_to_account
    errors.add(:inbox, 'não pertence à conta') if inbox.present? && inbox.account_id != account_id
  end
end
