class Product < ApplicationRecord
  # Limite de "estoque baixo" quando o produto não define o seu.
  DEFAULT_LOW_STOCK_THRESHOLD = 5

  belongs_to :account
  has_many :deal_products, dependent: :restrict_with_error
  has_many :deals, through: :deal_products

  validates :name, presence: true
  validates :amount, numericality: { only_integer: true, greater_than_or_equal_to: 0 }
  validates :quantity_available, numericality: { only_integer: true, greater_than_or_equal_to: 0 }, allow_nil: true
  validates :low_stock_threshold, numericality: { only_integer: true, greater_than_or_equal_to: 0 }, allow_nil: true

  before_validation :default_quantity_available

  scope :ordered, -> { order(name: :asc) }
  scope :active, -> { where(active: true) }

  def amount_in_reais
    amount.to_i / 100.0
  end

  def effective_low_stock_threshold
    low_stock_threshold.nil? ? DEFAULT_LOW_STOCK_THRESHOLD : low_stock_threshold
  end

  def out_of_stock?
    track_stock? && quantity_available.to_i <= 0
  end

  def low_stock?
    track_stock? && !out_of_stock? && quantity_available.to_i <= effective_low_stock_threshold
  end

  private

  # Ligar o controle sem informar a quantidade começa em zero (sem estoque),
  # nunca em "infinito": o aviso aparece e ninguém vincula sem perceber.
  def default_quantity_available
    self.quantity_available = 0 if track_stock? && quantity_available.nil?
  end
end
