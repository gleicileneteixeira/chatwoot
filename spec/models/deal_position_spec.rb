require 'rails_helper'

describe Deal do
  let!(:account) { create(:account) }
  let!(:pipeline) { Pipeline.create!(account: account, name: 'Vendas') }
  let!(:stage) { Stage.create!(account: account, pipeline: pipeline, name: 'Negociação') }
  let!(:next_stage) { Stage.create!(account: account, pipeline: pipeline, name: 'Pago') }
  let!(:contact) { create(:contact, account: account) }

  def create_deal(name, deal_stage)
    Deal.create!(account: account, pipeline: pipeline, stage: deal_stage, contact: contact, name: name)
  end

  it 'negócio novo entra no fim da fila da etapa' do
    first = create_deal('Primeiro', stage)
    second = create_deal('Segundo', stage)

    expect(second.position).to be > first.position
  end

  it 'mudança de etapa sem posição cai no fim da fila da etapa nova' do
    waiting = create_deal('Esperando', next_stage)
    moved = create_deal('Movido', stage)

    moved.update!(stage: next_stage)

    expect(moved.position).to be > waiting.position
  end

  it 'mudança de etapa com posição definida respeita a posição' do
    create_deal('Esperando', next_stage)
    moved = create_deal('Movido', stage)

    moved.update!(stage: next_stage, position: 1)

    expect(moved.position).to eq(1)
  end

  it 'reordenar dentro da mesma etapa fica onde soltou' do
    first = create_deal('Primeiro', stage)
    second = create_deal('Segundo', stage)

    second.update!(position: first.position - 1)

    expect(second.reload.position).to eq(first.position - 1)
  end
end
