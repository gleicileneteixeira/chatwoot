require 'rails_helper'

RSpec.describe Messages::BridgeDeliveryTimeoutJob do
  let(:account) { create(:account) }
  let(:channel) { Channel::TiktokLite.create!(account: account, webhook_url: 'http://example.com') }
  let(:inbox) { create(:inbox, channel: channel, account: account) }
  let(:conversation) { create(:conversation, account: account, inbox: inbox) }
  let(:message) { create(:message, account: account, inbox: inbox, conversation: conversation, message_type: :outgoing, status: :sent) }

  it 'marca falha visível com motivo quando a ponte não confirma no prazo' do
    described_class.perform_now(message.id)

    expect(message.reload).to be_failed
    expect(message.external_error).to eq('A ponte não confirmou a entrega. Toque para tentar de novo.')
  end

  it 'não mexe quando a ponte confirmou a entrega' do
    message.update!(status: :delivered, source_id: 'bridge-1')

    described_class.perform_now(message.id)

    expect(message.reload).to be_delivered
  end

  it 'não mexe em canal que confirma por outro caminho (WhatsApp)' do
    whatsapp_inbox = create(:inbox, account: account)
    whatsapp_conversation = create(:conversation, account: account, inbox: whatsapp_inbox)
    whatsapp_message = create(:message, account: account, inbox: whatsapp_inbox, conversation: whatsapp_conversation,
                                        message_type: :outgoing, status: :sent)

    described_class.perform_now(whatsapp_message.id)

    expect(whatsapp_message.reload).not_to be_failed
  end
end
