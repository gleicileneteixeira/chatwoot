# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Conversations::TiktokDmInviteService do
  let(:account) { create(:account) }
  let(:channel) { Channel::TiktokLite.create!(account: account, webhook_url: 'https://ponte.example.com/webhook/chatwoot') }
  let(:inbox) { create(:inbox, account: account, channel: channel) }
  let(:contact) { create(:contact, account: account) }
  let(:conversation) do
    create(:conversation, account: account, inbox: inbox, contact: contact,
                          additional_attributes: { 'tiktok_kind' => 'comment', 'tiktok_comment_id' => 'c1',
                                                   'tiktok_username' => 'maria.cnh' })
  end
  let(:ok_response) { instance_double(Net::HTTPResponse, code: '200', body: '{"status":"sent","dm_conversation_id":99}') }
  let(:text) { 'Oi! Vi seu comentário e te chamei aqui no DM.' }

  it 'envia uma vez com @ amarrado e guarda estado; segunda vez não chama a ponte' do
    bodies = []
    http = ->(_url, body, _headers) { bodies << JSON.parse(body); ok_response }
    expect(described_class.new(conversation: conversation, text: text, http: http).perform.ok).to be(true)
    expect(bodies.first['mention']).to eq('@maria.cnh')
    expect(bodies.first['comment_id']).to eq('c1')
    expect(conversation.reload.additional_attributes['tiktok_dm_invite_state']).to eq('sent')
    expect(described_class.new(conversation: conversation, text: 'outro texto', http: http).perform.ok).to be(true)
    expect(bodies.size).to eq(1)
  end

  it 'DM e comentário sem @ são recusados sem chamar a ponte' do
    conversation.update!(additional_attributes: { 'tiktok_kind' => 'dm', 'tiktok_username' => 'maria.cnh' })
    result = described_class.new(conversation: conversation, text: text, http: ->(*) { raise 'não deve chamar' }).perform
    expect(result.ok).to be(false)

    conversation.update!(additional_attributes: { 'tiktok_kind' => 'comment', 'tiktok_comment_id' => 'c1' })
    result = described_class.new(conversation: conversation, text: text, http: ->(*) { raise 'não deve chamar' }).perform
    expect(result.error).to include('@')
  end

  it 'texto vazio ou acima de 150 é recusado em português' do
    expect(described_class.new(conversation: conversation, text: ' ', http: ->(*) { raise }).perform.error)
      .to include('Escreva')
    expect(described_class.new(conversation: conversation, text: 'a' * 151, http: ->(*) { raise }).perform.error)
      .to include('150')
  end

  it 'falha da ponte vira motivo em português e fica pending' do
    http = ->(*) { instance_double(Net::HTTPResponse, code: '502', body: '{"error":"O DM pode ter caído em solicitações."}') }
    result = described_class.new(conversation: conversation, text: text, http: http).perform
    expect(result.ok).to be(false)
    expect(result.error).to eq('O DM pode ter caído em solicitações.')
    expect(conversation.reload.additional_attributes['tiktok_dm_invite_state']).to eq('pending')
  end

  it 'timeout mantém pending, mesma chave e mesmo texto no retry' do
    keys = []
    texts = []
    http = lambda do |_url, body, headers|
      keys << headers['Idempotency-Key']
      texts << JSON.parse(body)['text']
      raise Net::ReadTimeout
    end
    described_class.new(conversation: conversation, text: text, http: http).perform
    described_class.new(conversation: conversation.reload, text: 'texto trocado', http: http).perform
    expect(keys.uniq.size).to eq(1)
    expect(texts.uniq).to eq([text])
  end
end
