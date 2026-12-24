require 'rails_helper'

RSpec.describe Messages::BridgeStuckMessagesSweepJob do
  let(:account) { create(:account) }
  let(:channel) { Channel::TiktokLite.create!(account: account, webhook_url: 'http://example.com') }
  let(:inbox) { create(:inbox, channel: channel, account: account) }
  let(:conversation) { create(:conversation, account: account, inbox: inbox) }

  def outgoing_message(attrs = {})
    create(:message, { account: account, inbox: inbox, conversation: conversation,
                       message_type: :outgoing, status: :sent }.merge(attrs))
  end

  it 'marca falha visível com motivo na mensagem antiga presa em enviando' do
    message = outgoing_message
    # Criada antes do timeout por mensagem existir: sem job agendado,
    # presa há horas em "enviando".
    message.update_columns(created_at: 3.hours.ago, updated_at: 3.hours.ago) # rubocop:disable Rails/SkipsModelValidations

    described_class.perform_now

    expect(message.reload).to be_failed
    expect(message.external_error).to eq('A ponte não confirmou a entrega. Toque para tentar de novo.')
  end

  it 'não mexe em mensagem recente ainda dentro do prazo de confirmação' do
    message = outgoing_message

    described_class.perform_now

    expect(message.reload).not_to be_failed
  end

  it 'não mexe quando a ponte confirmou a entrega' do
    message = outgoing_message(status: :delivered, source_id: 'bridge-1')
    message.update_columns(created_at: 3.hours.ago, updated_at: 3.hours.ago) # rubocop:disable Rails/SkipsModelValidations

    described_class.perform_now

    expect(message.reload).to be_delivered
  end

  it 'não mexe em canal que confirma por outro caminho (WhatsApp)' do
    whatsapp_inbox = create(:inbox, account: account)
    whatsapp_conversation = create(:conversation, account: account, inbox: whatsapp_inbox)
    whatsapp_message = create(:message, account: account, inbox: whatsapp_inbox, conversation: whatsapp_conversation,
                                        message_type: :outgoing, status: :sent)
    whatsapp_message.update_columns(created_at: 3.hours.ago, updated_at: 3.hours.ago) # rubocop:disable Rails/SkipsModelValidations

    described_class.perform_now

    expect(whatsapp_message.reload).not_to be_failed
  end

  it 'não mexe em nota privada nem em mensagem recebida' do
    private_note = outgoing_message(private: true)
    private_note.update_columns(created_at: 3.hours.ago, updated_at: 3.hours.ago) # rubocop:disable Rails/SkipsModelValidations
    incoming = outgoing_message(message_type: :incoming)
    incoming.update_columns(created_at: 3.hours.ago, updated_at: 3.hours.ago) # rubocop:disable Rails/SkipsModelValidations

    described_class.perform_now

    expect(private_note.reload).not_to be_failed
    expect(incoming.reload).not_to be_failed
  end
end
