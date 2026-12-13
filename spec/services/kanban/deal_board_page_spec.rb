require 'rails_helper'

describe Kanban::DealBoardPage do
  let!(:account) { create(:account) }
  let!(:pipeline) { Pipeline.create!(account: account, name: 'Vendas') }
  let!(:stage) { Stage.create!(account: account, pipeline: pipeline, name: 'Negociação') }
  let!(:next_stage) { Stage.create!(account: account, pipeline: pipeline, name: 'Pago') }
  let!(:contact) { create(:contact, account: account) }

  def create_deal(name, deal_stage, amount_in_cents: 1000)
    Deal.create!(account: account, pipeline: pipeline, stage: deal_stage, contact: contact,
                 name: name, amount_in_cents: amount_in_cents)
  end

  def scope
    account.deals.where(pipeline_id: pipeline.id).order(:stage_id, :position, :id)
  end

  before do
    20.times { |index| create_deal("Negócio #{index}", stage) }
    3.times { |index| create_deal("Pago #{index}", next_stage, amount_in_cents: 5000) }
  end

  it 'primeira página traz 15 por etapa e os totais reais' do
    page = described_class.new(scope, {}).perform

    expect(page[:per_stage]).to eq(15)
    expect(page[:deals].count { |deal| deal.stage_id == stage.id }).to eq(15)
    expect(page[:deals].count { |deal| deal.stage_id == next_stage.id }).to eq(3)
    expect(page[:stage_totals][stage.id]).to eq(total: 20, amount_in_cents: 20_000)
    expect(page[:stage_totals][next_stage.id]).to eq(total: 3, amount_in_cents: 15_000)
  end

  it 'página seguinte de uma etapa continua de onde parou, na ordem da fila' do
    first_page = described_class.new(scope, {}).perform[:deals].select { |deal| deal.stage_id == stage.id }
    next_page = described_class.new(scope, { stage_id: stage.id, offset: 15 }).perform

    expect(next_page[:deals].size).to eq(5)
    expect(next_page[:deals].map(&:id) & first_page.map(&:id)).to be_empty
    expect(next_page[:stage_totals][stage.id][:total]).to eq(20)
  end

  it 'totais respeitam o escopo filtrado' do
    page = described_class.new(scope.where(status: :won), {}).perform

    expect(page[:deals]).to be_empty
    expect(page[:stage_totals]).to be_empty
  end
end
