require 'rails_helper'

RSpec.describe UpdateLastSeenJob do
  let!(:account) { create(:account) }
  let!(:conversation) { create(:conversation, account: account, status: 'open') }
  let!(:agent) { create(:user, account: account, role: :agent) }
  let!(:other_agent) { create(:user, account: account, role: :agent) }

  before do
    account.enable_features!('agent_conversation_viewed')
  end

  def viewed_messages
    conversation.messages.where(message_type: :activity)
                .where('content LIKE ?', 'Conversa visualizada por %')
  end

  it 'records the first view' do
    described_class.perform_now(conversation.id, agent, Time.current)

    expect(viewed_messages.count).to eq(1)
    expect(viewed_messages.first.sender).to eq(agent)
  end

  it 'does not record again when the same agent views consecutively' do
    described_class.perform_now(conversation.id, agent, Time.current)
    described_class.perform_now(conversation.id, agent, Time.current + 30.minutes)
    described_class.perform_now(conversation.id, agent, Time.current + 50.minutes)

    expect(viewed_messages.count).to eq(1)
  end

  it 'records again when a different agent viewed in between' do
    described_class.perform_now(conversation.id, agent, Time.current)
    described_class.perform_now(conversation.id, other_agent, Time.current + 10.minutes)
    described_class.perform_now(conversation.id, agent, Time.current + 20.minutes)

    expect(viewed_messages.count).to eq(3)
    expect(viewed_messages.order(:id).map(&:sender)).to eq([agent, other_agent, agent])
  end

  it 'does not record when the conversation is not open' do
    conversation.update!(status: 'resolved')

    described_class.perform_now(conversation.id, agent, Time.current)

    expect(viewed_messages.count).to eq(0)
  end
end
