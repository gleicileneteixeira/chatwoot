# Coluna personalizada do kanban de Leads (conversas), por conta.
# A conversa marcada nela continua com o status dela (aberta segue
# aberta); arrastar para Aberto/Pendente/Adiado/Resolvido limpa a marca e
# muda o status. Excluir a coluna devolve os cards para a coluna do
# status de cada um (dependent: :nullify).
class LeadColumn < ApplicationRecord
  FIXED_KEYS = %w[open pending snoozed resolved].freeze

  belongs_to :account
  has_many :conversations, dependent: :nullify, inverse_of: :lead_column

  validates :name, presence: true, uniqueness: { scope: :account_id, case_sensitive: false }
  validates :color, format: { with: /\A#[0-9a-fA-F]{6}\z/ }

  scope :ordered, -> { order(:position, :id) }

  before_validation :assign_position, on: :create

  def board_key
    "custom:#{id}"
  end

  # Ordem do quadro inteiro: chaves salvas na conta, com as fixas e
  # personalizadas que faltarem entrando no fim, na ordem natural.
  # Chave de coluna excluída sai da lista.
  def self.board_order(account)
    saved = Array(account.leads_board_order).map(&:to_s)
    valid = FIXED_KEYS + account.lead_columns.ordered.map(&:board_key)
    order = saved & valid
    # Coluna fixa nova (Adiado) entra no lugar natural dela, depois do
    # Pendente, mesmo em conta com ordem salva de antes dela existir.
    (valid - order).each do |key|
      pending_index = order.index('pending') if key == 'snoozed'
      pending_index ? order.insert(pending_index + 1, key) : order << key
    end
    order
  end

  # Colunas fixas ocultas do quadro (ocultar não exclui nem muda o
  # status de ninguém; a ordem salva continua valendo ao reexibir).
  # Só chaves fixas conhecidas entram, sem duplicar.
  def self.hidden_fixed_keys(account)
    Array(account.leads_hidden_columns).map(&:to_s) & FIXED_KEYS
  end

  private

  def assign_position
    return if position.to_i.positive? || account.blank?

    self.position = (account.lead_columns.maximum(:position) || 0) + 1
  end
end
