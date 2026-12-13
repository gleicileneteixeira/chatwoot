require 'rails_helper'

RSpec.describe ConversationFlow do
  let(:account) { create(:account) }
  let(:flow) do
    described_class.new(account: account, name: 'Teste', trigger_type: 'message_received',
                        trigger_config: { 'keywords' => %w[pix boleto], 'keyword_operator' => 'contains' })
  end

  describe '#trigger_matches?' do
    it 'matches keyword contained in the message' do
      message = instance_double(Message, content: 'Quero pagar no PIX hoje')
      expect(flow.trigger_matches?(message: message)).to be(true)
    end

    it 'does not match without keyword' do
      message = instance_double(Message, content: 'Bom dia')
      expect(flow.trigger_matches?(message: message)).to be(false)
    end

    it 'matches any message when keywords are empty' do
      flow.trigger_config = {}
      message = instance_double(Message, content: 'Oi')
      expect(flow.trigger_matches?(message: message)).to be(true)
    end

    it 'respects only_unassigned' do
      flow.trigger_config = { 'only_unassigned' => true }
      assigned = instance_double(Conversation, assignee_id: 1)
      unassigned = instance_double(Conversation, assignee_id: nil)
      expect(flow.trigger_matches?(conversation: assigned)).to be(false)
      expect(flow.trigger_matches?(conversation: unassigned)).to be(true)
    end

    it 'respects stage and label filters' do
      flow.trigger_config = { 'stage_id' => 5, 'label' => 'quente' }
      deal = instance_double(Deal, stage_id: 5, pipeline_id: 1)
      expect(flow.trigger_matches?(deal: deal, label: 'Quente')).to be(true)
      expect(flow.trigger_matches?(deal: deal, label: 'frio')).to be(false)
    end
  end

  it 'accepts the robust trigger types' do
    %w[message_received message_sent deal_moved_to_stage deal_won label_added].each do |trigger|
      flow.trigger_type = trigger
      expect(flow).to be_valid
    end
  end
end

RSpec.describe ConversationFlowStep do
  it 'accepts the deal blocks' do
    %w[move_deal_stage create_deal add_contact_labels notify_agent send_audio set_variable].each do |block|
      expect(described_class::BLOCK_TYPES).to include(block)
    end
  end
end
