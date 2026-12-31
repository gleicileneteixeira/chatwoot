# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Conversations::TiktokCommentComboService do
  let(:account) { create(:account) }
  let(:channel) { Channel::TiktokLite.create!(account: account, webhook_url: 'https://ponte.example.com/webhook/chatwoot') }
  let(:inbox) { create(:inbox, account: account, channel: channel) }
  let(:contact) { create(:contact, account: account) }
  let(:user) { create(:user) }
  let(:conversation) do
    create(:conversation, account: account, inbox: inbox, contact: contact,
                          additional_attributes: { 'tiktok_kind' => 'comment', 'tiktok_comment_id' => 'c1',
                                                   'tiktok_username' => 'maria.cnh' })
  end
  let(:reply_text) { '@maria.cnh Oi! Te chamei no DM para te atender melhor.' }
  let(:dm_text) { 'Oi! Vi seu comentário e te chamei aqui no DM.' }

  def fake_service(result, calls, name)
    service = Object.new
    service.define_singleton_method(:perform) do
      calls << name
      result
    end
    service
  end

  def ok_like(calls)
    fake_service(Conversations::TiktokCommentLikeService::Result.new(ok: true, state: 'liked'), calls, :like)
  end

  def ok_dm(calls)
    fake_service(
      Conversations::TiktokDmInviteService::Result.new(ok: true, state: 'sent', dm_conversation_id: 99), calls, :dm
    )
  end

  def reply_creator(calls)
    lambda do |conv, text, sender|
      calls << :reply
      create(:message, account: account, inbox: inbox, conversation: conv, sender: sender,
                       message_type: :outgoing, content: text, status: :sent)
    end
  end

  def build(calls, like: ok_like(calls), dm: ok_dm(calls), creator: reply_creator(calls),
            reply: reply_text, dm_text_arg: dm_text)
    described_class.new(conversation: conversation, reply_text: reply, dm_text: dm_text_arg,
                        user: user, like_service: like, dm_service: dm, reply_creator: creator)
  end

  it 'roda na ordem curtir, responder, chamar no DM e guarda feito' do
    calls = []
    result = build(calls).perform
    expect(result.ok).to be(true)
    expect(calls).to eq(%i[like reply dm])
    expect(result.steps).to eq('like' => 'liked', 'reply' => 'sent', 'dm' => 'sent')
    attrs = conversation.reload.additional_attributes
    expect(attrs['tiktok_comment_combo_state']).to eq('done')
    expect(attrs['tiktok_comment_combo_reply_message_id']).to be_present

    # Segundo clique não repete nada.
    calls.clear
    expect(build(calls).perform.ok).to be(true)
    expect(calls).to be_empty
  end

  it 'curtir falhando para tudo, com motivo em português e passos aguardando' do
    calls = []
    like = fake_service(
      Conversations::TiktokCommentLikeService::Result.new(ok: false, state: 'pending', error: 'TikTok não aceitou agora.'),
      calls, :like
    )
    result = build(calls, like: like).perform
    expect(result.ok).to be(false)
    expect(result.state).to eq('partial')
    expect(result.steps).to eq('like' => 'pending', 'reply' => 'waiting', 'dm' => 'waiting')
    expect(result.error).to include('Curtir falhou')
    expect(calls).to eq([:like])
  end

  it 'DM falhando guarda parcial e retry só chama no DM, sem repetir curtida nem resposta' do
    calls = []
    dm = fake_service(
      Conversations::TiktokDmInviteService::Result.new(ok: false, state: 'pending', error: 'DM em solicitações.'),
      calls, :dm
    )
    result = build(calls, dm: dm).perform
    expect(result.ok).to be(false)
    expect(result.steps).to eq('like' => 'liked', 'reply' => 'sent', 'dm' => 'pending')
    expect(result.error).to include('só chama no DM')
    expect(calls).to eq(%i[like reply dm])

    calls.clear
    retry_result = build(calls, reply: 'texto trocado', dm_text_arg: 'outro').perform
    expect(retry_result.ok).to be(true)
    expect(calls).to eq([:dm])
    expect(conversation.messages.where(message_type: :outgoing).count).to eq(1)
  end

  it 'resposta falhando não chama no DM e retry não repete a curtida' do
    calls = []
    creator = ->(*_args) { calls << :reply; raise StandardError, 'boom' }
    result = build(calls, creator: creator).perform
    expect(result.ok).to be(false)
    expect(result.steps).to eq('like' => 'liked', 'reply' => 'pending', 'dm' => 'waiting')
    expect(result.error).to include('Não consegui responder')
    expect(calls).to eq(%i[like reply])

    calls.clear
    expect(build(calls).perform.ok).to be(true)
    expect(calls).to eq(%i[reply dm])
  end

  it 'DM e textos inválidos são recusados em português sem chamar nada' do
    conversation.update!(additional_attributes: { 'tiktok_kind' => 'dm', 'tiktok_username' => 'maria.cnh' })
    calls = []
    expect(build(calls).perform.error).to include('comentário')
    expect(calls).to be_empty

    conversation.update!(additional_attributes: { 'tiktok_kind' => 'comment', 'tiktok_comment_id' => 'c1',
                                                  'tiktok_username' => 'maria.cnh' })
    expect(build(calls, reply: 'a' * 151).perform.error).to include('150')
    expect(build(calls, dm_text_arg: ' ').perform.error).to include('Escreva')
    expect(calls).to be_empty
    expect(conversation.reload.additional_attributes['tiktok_comment_combo_state']).to be_nil
  end
end
