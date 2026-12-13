require 'rails_helper'

describe 'estoque do produto no vínculo com o negócio' do
  let!(:account) { create(:account) }
  let!(:creator) { create(:user, account: account) }
  let!(:pipeline) { Pipeline.create!(account: account, name: 'Vendas') }
  let!(:stage) { Stage.create!(account: account, pipeline: pipeline, name: 'Negociação') }
  let!(:contact) { create(:contact, account: account) }
  let!(:deal) do
    Deal.create!(account: account, pipeline: pipeline, stage: stage, contact: contact,
                 name: 'Negócio', creator: creator)
  end

  def product_with_stock(quantity, threshold: nil)
    Product.create!(account: account, name: 'Produto', amount: 1000, track_stock: true,
                    quantity_available: quantity, low_stock_threshold: threshold)
  end

  it 'baixa a quantidade do vínculo ao vincular' do
    product = product_with_stock(10)

    link = deal.deal_products.create!(product: product, quantity: 3)

    expect(product.reload.quantity_available).to eq(7)
    expect(link.stock_reserved_quantity).to eq(3)
  end

  it 'devolve o estoque ao desvincular' do
    product = product_with_stock(10)
    link = deal.deal_products.create!(product: product, quantity: 4)

    link.destroy!

    expect(product.reload.quantity_available).to eq(10)
  end

  it 'devolve o estoque ao excluir o negócio' do
    product = product_with_stock(10)
    deal.deal_products.create!(product: product, quantity: 2)

    deal.destroy!

    expect(product.reload.quantity_available).to eq(10)
  end

  it 'recusa vincular sem estoque suficiente, sem deixar negativo' do
    product = product_with_stock(2)

    link = deal.deal_products.new(product: product, quantity: 3)

    expect(link.save).to be(false)
    expect(link.errors.full_messages.join).to include(product.name)
    expect(product.reload.quantity_available).to eq(2)
    expect(deal.deal_products.count).to eq(0)
  end

  it 'recusa vincular produto sem estoque' do
    product = product_with_stock(0)

    expect(deal.deal_products.new(product: product, quantity: 1).save).to be(false)
    expect(product.reload.quantity_available).to eq(0)
  end

  it 'produto sem controle de estoque vincula como hoje, sem baixar nada' do
    product = Product.create!(account: account, name: 'Serviço', amount: 1000)

    link = deal.deal_products.create!(product: product, quantity: 50)

    expect(link.stock_reserved_quantity).to eq(0)
    expect(product.reload.quantity_available).to be_nil
    expect(product.low_stock?).to be(false)
    expect(product.out_of_stock?).to be(false)

    link.destroy!
    expect(product.reload.quantity_available).to be_nil
  end

  it 'devolve mesmo se o controle for desligado depois de vincular' do
    product = product_with_stock(10)
    link = deal.deal_products.create!(product: product, quantity: 3)
    product.update!(track_stock: false)

    link.destroy!

    expect(product.reload.quantity_available).to eq(10)
  end

  it 'estoque baixo usa o limite do produto ou o padrão' do
    expect(product_with_stock(5).low_stock?).to be(true)
    expect(product_with_stock(6).low_stock?).to be(false)
    expect(product_with_stock(6, threshold: 10).low_stock?).to be(true)
    expect(product_with_stock(0).out_of_stock?).to be(true)
    expect(product_with_stock(0).low_stock?).to be(false)
  end

  it 'ligar o controle sem quantidade começa em zero e quantidade negativa é recusada' do
    product = Product.create!(account: account, name: 'Novo', amount: 1000, track_stock: true)
    expect(product.quantity_available).to eq(0)

    expect(Product.new(account: account, name: 'X', amount: 0, track_stock: true,
                       quantity_available: -1)).not_to be_valid
  end
end
