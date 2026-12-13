require 'rails_helper'

# Chamar fluxo no meio da conversa (igual macro): gatilho manual
# válido, start devolve a execução e o motivo quando bloqueia.
RSpec.describe 'manual flow execute' do
  let(:account) { create(:account) }
  let(:inbox) { create(:inbox, account: account) }
  let(:conversation) { create(:conversation, account: account, inbox: inbox) }
  let(:flow) do
    flow = ConversationFlow.create!(account: account, name: 'Manual', trigger_type: 'manual')
    flow.steps.create!(block_type: 'start', position: 1, config: {})
    flow
  end

  it 'accepts the manual trigger type' do
    expect(flow).to be_valid
  end

  it 'start returns the run and logs who called it' do
    executor = ConversationFlows::ExecutorService.new(
      flow, conversation, trigger_label: 'manual, chamado por Teste'
    )
    run = executor.start
    expect(run).to be_present
    expect(run.status).to eq('completed')
    expect(run.data['log'].first['entry']).to include('manual, chamado por Teste')
  end

  it 'reports already_running instead of failing silently' do
    ConversationFlowRun.create!(
      account: account, conversation_flow: flow, conversation: conversation,
      status: 'waiting', data: {}
    )
    executor = ConversationFlows::ExecutorService.new(flow, conversation)
    expect(executor.start).to be_nil
    expect(executor.blocked_reason).to eq('already_running')
  end
end
