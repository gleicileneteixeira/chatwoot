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

  it 'records once per agent until a new real message arrives' do
    described_class.perform_now(conversation.id, agent, Time.current)
    described_class.perform_now(conversation.id, other_agent, Time.current + 10.minutes)
    described_class.perform_now(conversation.id, agent, Time.current + 20.minutes)

    expect(viewed_messages.count).to eq(2)
    expect(viewed_messages.order(:id).map(&:sender)).to eq([agent, other_agent])
  end

  it 'records again for the same agent after a new incoming message' do
    described_class.perform_now(conversation.id, agent, Time.current)
    create(:message, conversation: conversation, account: account, message_type: :incoming)
    described_class.perform_now(conversation.id, agent, Time.current + 10.minutes)
    described_class.perform_now(conversation.id, agent, Time.current + 20.minutes)

    expect(viewed_messages.count).to eq(2)
  end

  it 'does not repeat over legacy records saved with the contact as sender' do
    conversation.messages.create!(
      account_id: account.id, inbox_id: conversation.inbox_id,
      message_type: :activity, content_type: :text,
      content: "Conversa visualizada por #{agent.id} - #{agent.name}",
      sender: conversation.contact
    )

    described_class.perform_now(conversation.id, agent, Time.current)

    expect(viewed_messages.count).to eq(1)
  end

  it 'does not record when the conversation is not open' do
    conversation.update!(status: 'resolved')

    described_class.perform_now(conversation.id, agent, Time.current)

    expect(viewed_messages.count).to eq(0)
  end
end
