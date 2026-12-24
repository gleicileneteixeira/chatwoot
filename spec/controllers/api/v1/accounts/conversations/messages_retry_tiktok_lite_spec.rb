require 'rails_helper'

RSpec.describe 'Retry de mensagem TikTok Lite', type: :request do
  let(:account) { create(:account) }
  let(:agent) { create(:user, account: account, role: :administrator) }
  let(:channel) { Channel::TiktokLite.create!(account: account, webhook_url: 'http://example.com/bridge') }
  let(:inbox) { create(:inbox, channel: channel, account: account) }
  let(:conversation) { create(:conversation, account: account, inbox: inbox) }
  let!(:message) do
    create(:message, account: account, inbox: inbox, conversation: conversation,
                     message_type: :outgoing, status: :failed, content: 'Oi')
  end

  it 'tentar de novo reusa a mesma mensagem e redispara para a ponte' do
    expect(WebhookJob).to receive(:perform_later).with('http://example.com/bridge', hash_including(event: 'message_created'), :api_inbox_webhook, anything)
    expect(Messages::BridgeDeliveryTimeoutJob).to receive(:set).and_call_original

    post "/api/v1/accounts/#{account.id}/conversations/#{conversation.display_id}/messages/#{message.id}/retry",
         headers: agent.create_new_auth_token

    expect(response).to have_http_status(:success)
    expect(conversation.messages.count).to eq(1)
    expect(message.reload).to be_sent
  end
end
