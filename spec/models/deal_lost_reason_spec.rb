require 'rails_helper'

describe DealLostReason do
  let!(:account) { create(:account) }

  it 'semeia os motivos padrão antigos na primeira leitura' do
    described_class.ensure_defaults!(account)

    expect(account.deal_lost_reasons.ordered.pluck(:name)).to eq(described_class::DEFAULT_NAMES)
    expect(account.deal_lost_reasons.active.count).to eq(5)
  end

  it 'não semeia de novo nem duplica nome na mesma conta' do
    described_class.ensure_defaults!(account)
    described_class.ensure_defaults!(account)

    expect(account.deal_lost_reasons.count).to eq(5)
    duplicate = account.deal_lost_reasons.new(name: 'desistiu')
    expect(duplicate).not_to be_valid
  end

  it 'desativar não apaga o motivo salvo no negócio' do
    described_class.ensure_defaults!(account)
    pipeline = Pipeline.create!(account: account, name: 'Vendas')
    stage = Stage.create!(account: account, pipeline: pipeline, name: 'Negociação')
    contact = create(:contact, account: account)
    deal = Deal.create!(account: account, pipeline: pipeline, stage: stage,
                        contact: contact, name: 'Negócio', status: :lost, lost_reason: 'Desistiu')

    account.deal_lost_reasons.find_by(name: 'Desistiu').update!(active: false)

    expect(deal.reload.lost_reason).to eq('Desistiu')
    expect(account.deal_lost_reasons.active.pluck(:name)).not_to include('Desistiu')
  end
end
