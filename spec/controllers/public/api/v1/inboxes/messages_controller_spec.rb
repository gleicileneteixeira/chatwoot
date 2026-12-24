require 'rails_helper'

RSpec.describe 'Public::Api::V1::Inboxes::Messages', type: :request do
  let(:account) { create(:account) }
  let(:channel) { Channel::TiktokLite.create!(account: account, webhook_url: 'http://example.com') }
  let(:inbox) { create(:inbox, channel: channel, account: account) }
  let(:contact_inbox) { create(:contact_inbox, inbox: inbox) }
  let(:conversation) { create(:conversation, account: account, inbox: inbox, contact_inbox: contact_inbox) }
  let(:message) { create(:message, account: account, inbox: inbox, conversation: conversation, message_type: :outgoing, status: :sent) }

  def update_message(params)
    patch "/public/api/v1/inboxes/#{channel.identifier}/contacts/#{contact_inbox.source_id}/conversations/#{conversation.display_id}/messages/#{message.id}",
          params: params
  end

  it 'ponte confirma entrega: status delivered com source_id' do
    update_message(status: 'delivered', source_id: 'bridge-1')

    expect(response).to have_http_status(:success)
    expect(message.reload).to be_delivered
    expect(message.source_id).to eq('bridge-1')
  end

  it 'ponte devolve erro: status failed com motivo exibido na bolha' do
    update_message(status: 'failed', external_error: 'Sessão do TikTok expirada')

    expect(response).to have_http_status(:success)
    expect(message.reload).to be_failed
    expect(message.external_error).to eq('Sessão do TikTok expirada')
  end
end
