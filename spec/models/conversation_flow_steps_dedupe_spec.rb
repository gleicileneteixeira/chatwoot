require 'rails_helper'

RSpec.describe ConversationFlow do
  let(:account) { create(:account) }
  let(:flow) { described_class.create!(account: account, name: 'Fluxo dedupe', trigger_type: 'manual') }

  it 'não cria cópia quando o mesmo bloco vai duas vezes no salvamento' do
    flow.update!(
      steps_attributes: [
        { block_type: 'start', position: 1, config: { '_x' => 320, '_y' => 32 } },
        { block_type: 'create_deal', position: 2, config: { 'pipeline_id' => '3', '_x' => 320, '_y' => 180 } },
        { block_type: 'create_deal', position: 2, config: { 'pipeline_id' => '3', '_x' => 320, '_y' => 180 } }
      ]
    )

    expect(flow.steps.count).to eq(2)

    step = flow.steps.find_by(block_type: 'create_deal')
    flow.update!(
      steps_attributes: [
        { id: step.id, block_type: 'create_deal', position: 2, config: { 'pipeline_id' => '3', '_x' => 560, '_y' => 180 } },
        { id: step.id, block_type: 'create_deal', position: 2, config: { 'pipeline_id' => '3', '_x' => 560, '_y' => 180 } }
      ]
    )

    expect(flow.steps.count).to eq(2)
    expect(step.reload.config['_x']).to eq(560)
  end

  it 'bloco igual de propósito, em outra posição, continua entrando' do
    flow.update!(
      steps_attributes: [
        { block_type: 'create_deal', position: 1, config: { 'pipeline_id' => '3', '_x' => 320, '_y' => 32 } },
        { block_type: 'create_deal', position: 2, config: { 'pipeline_id' => '3', '_x' => 320, '_y' => 180 } }
      ]
    )

    expect(flow.steps.count).to eq(2)
  end
end
