require 'rails_helper'

# Pacote 45: caminho único de chamar fluxo na mão (lançador da
# conversa e ação de macro Iniciar fluxo), mesmas travas.
RSpec.describe ConversationFlows::ManualCallService do
  let(:account) { create(:account) }
  let(:inbox) { create(:inbox, account: account) }
  let(:conversation) { create(:conversation, account: account, inbox: inbox) }
  let(:user) { create(:user, account: account) }
  let(:flow) do
    flow = ConversationFlow.create!(account: account, name: 'Manual 45', trigger_type: 'manual')
    flow.steps.create!(block_type: 'start', position: 1, config: {})
    flow
  end

  it 'starts the flow and notes who called it' do
    result = described_class.new(flow: flow, conversation: conversation, user: user).perform
    expect(result.success?).to be(true)
    expect(conversation.messages.where(private: true).pluck(:content).join)
      .to include("Fluxo de automação chamado: Manual 45 (por #{user.name})")
  end

  it 'blocks inactive and other-inbox flows with visible reason' do
    flow.update!(active: false)
    result = described_class.new(flow: flow, conversation: conversation, user: user).perform
    expect(result.error_code).to eq('flow_inactive')

    other = create(:inbox, account: account)
    flow.update!(active: true, inbox: other)
    result = described_class.new(flow: flow, conversation: conversation, user: user).perform
    expect(result.error_code).to eq('flow_other_inbox')
    expect(conversation.messages.where(private: true).pluck(:content).join).to include('outra caixa de entrada')
  end

  it 'blocks when the same flow is already running in the conversation' do
    ConversationFlowRun.create!(account: account, conversation_flow: flow, conversation: conversation,
                                status: 'waiting', data: {})
    result = described_class.new(flow: flow, conversation: conversation, user: user).perform
    expect(result.error_code).to eq('already_running')
  end
end
