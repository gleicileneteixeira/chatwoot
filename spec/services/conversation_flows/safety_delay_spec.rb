require 'rails_helper'

RSpec.describe 'Delay de segurança do fluxo (pacote 44)' do
  it 'padrão 3s, mínimo 2s, nunca zero, teto 60s' do
    account = create(:account)
    # Não existe factory de conversation_flow: os specs do motor criam direto.
    flow = ConversationFlow.create!(account: account, name: 'Delay segurança', trigger_type: 'message_received')
    executor = ConversationFlows::ExecutorService.new(flow, nil)
    expect(executor.send(:safety_delay_seconds)).to eq(3)
    flow.update!(trigger_config: { 'safety_delay_seconds' => 0 })
    expect(executor.send(:safety_delay_seconds)).to eq(3)
    flow.update!(trigger_config: { 'safety_delay_seconds' => 1 })
    expect(executor.send(:safety_delay_seconds)).to eq(2)
    flow.update!(trigger_config: { 'safety_delay_seconds' => 999 })
    expect(executor.send(:safety_delay_seconds)).to eq(60)
  end
end
