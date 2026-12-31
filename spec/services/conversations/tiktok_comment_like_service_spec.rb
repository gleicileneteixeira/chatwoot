# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Conversations::TiktokCommentLikeService do
  let(:account) { create(:account) }
  let(:channel) { Channel::TiktokLite.create!(account: account, webhook_url: 'https://ponte.example.com/webhook/chatwoot') }
  let(:inbox) { create(:inbox, account: account, channel: channel) }
  let(:contact) { create(:contact, account: account) }
  let(:conversation) do
    create(:conversation, account: account, inbox: inbox, contact: contact,
                          additional_attributes: { 'tiktok_kind' => 'comment', 'tiktok_comment_id' => 'c1',
                                                   'tiktok_username' => 'maria.cnh' })
  end
  let(:ok_response) { instance_double(Net::HTTPResponse, code: '200', body: '{"status":"liked"}') }

  it 'curte uma vez e guarda estado; segunda vez não chama a ponte' do
    calls = 0
    http = ->(*_args) { calls += 1; ok_response }
    expect(described_class.new(conversation: conversation, http: http).perform.ok).to be(true)
    expect(conversation.reload.additional_attributes['tiktok_comment_like_state']).to eq('liked')
    expect(described_class.new(conversation: conversation, http: http).perform.ok).to be(true)
    expect(calls).to eq(1)
  end

  it 'DM é recusada sem chamar a ponte' do
    conversation.update!(additional_attributes: { 'tiktok_kind' => 'dm', 'tiktok_username' => 'maria.cnh' })
    result = described_class.new(conversation: conversation, http: ->(*) { raise 'não deve chamar' }).perform
    expect(result.ok).to be(false)
    expect(result.error).to include('comentário')
  end

  it 'falha da ponte vira motivo em português e não marca curtido' do
    http = ->(*) { instance_double(Net::HTTPResponse, code: '502', body: '{"error":"TikTok não aceitou a curtida agora."}') }
    result = described_class.new(conversation: conversation, http: http).perform
    expect(result.ok).to be(false)
    expect(result.error).to eq('TikTok não aceitou a curtida agora.')
    expect(conversation.reload.additional_attributes['tiktok_comment_like_state']).to eq('pending')
  end

  it 'timeout mantém pending com a mesma chave de idempotência' do
    keys = []
    http = ->(_url, _body, headers) { keys << headers['Idempotency-Key']; raise Net::ReadTimeout }
    2.times { described_class.new(conversation: conversation.reload, http: http).perform }
    expect(keys.uniq.size).to eq(1)
  end
end
