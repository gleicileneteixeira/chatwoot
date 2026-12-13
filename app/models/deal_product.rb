class DealProduct < ApplicationRecord
  belongs_to :deal
  belongs_to :product

  validates :quantity, numericality: { only_integer: true, greater_than: 0 }
  validates :unit_amount_cents, numericality: { only_integer: true, greater_than_or_equal_to: 0 }
  validates :product_id, uniqueness: { scope: :deal_id }
  validate :product_belongs_to_account

  before_validation :set_unit_amount, on: :create
  before_create :reserve_stock
  before_destroy :return_stock
  after_create_commit :sync_deal_amount
  after_destroy_commit :sync_deal_amount
  after_create_commit :record_timeline_event_added
  after_destroy_commit :record_timeline_event_removed

  def line_total_cents
    quantity.to_i * unit_amount_cents.to_i
  end

  private

  # Baixa do estoque ao vincular (só produto com controle ligado). A linha do
  # produto é travada para duas vinculações simultâneas não passarem do zero;
  # sem estoque suficiente, o vínculo inteiro é recusado com aviso — nunca
  # fica negativo em silêncio.
  def reserve_stock
    return if product.blank? || !product.track_stock?

    product.with_lock do
      if product.quantity_available.to_i < quantity.to_i
        errors.add(:base, I18n.t('deals.stock.insufficient', product: product.name,
                                                             available: product.quantity_available.to_i,
                                                             requested: quantity.to_i))
        throw :abort
      end
      product.update!(quantity_available: product.quantity_available.to_i - quantity.to_i)
      self.stock_reserved_quantity = quantity.to_i
    end
  end

  # Devolve exatamente o que este vínculo baixou, mesmo se o controle de
  # estoque tiver sido desligado depois. Negócio excluído também passa aqui
  # (dependent: :destroy), então o estoque volta.
  def return_stock
    return if product.blank? || stock_reserved_quantity.to_i <= 0

    product.with_lock do
      product.update!(quantity_available: product.quantity_available.to_i + stock_reserved_quantity.to_i)
    end
  end

  def set_unit_amount
    # unit_amount_cents is never accepted from the client; always snapshot
    # the product price at link time so later price changes don't rewrite
    # the value of deals that are already closed or in progress.
    self.unit_amount_cents = product.amount.to_i if product.present?
  end

  def product_belongs_to_account
    return if product.blank? || deal.blank?
    return if product.account_id == deal.account_id

    errors.add(:product, 'must belong to the same account')
  end

  def record_timeline_event_added
    record_timeline_event('deal_product_added', 'deals.history.product_added')
  end

  def record_timeline_event_removed
    record_timeline_event('deal_product_removed', 'deals.history.product_removed')
  end

  def record_timeline_event(kind, i18n_key)
    return if deal.blank? || product.blank?

    deal.events.create!(
      account: deal.account, contact: deal.contact, kind: kind,
      title: I18n.t(i18n_key, product: product.name, default: product.name)
    )
  rescue StandardError => e
    Rails.logger.error("[DealProduct] timeline event failed: #{e.message}")
  end

  def sync_deal_amount
    return unless deal.value_mode == 'products_sum'

    deal.update(amount: deal.products_total_cents)
  rescue StandardError => e
    Rails.logger.error("[DealProduct] Failed to sync deal #{deal_id} amount: #{e.message}")
  end
end
