# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Conversations::TiktokOrigin do
  it 'lê o contrato canônico e monta reply_context para a ponte' do
    contact = create(:contact, name: 'Maria', additional_attributes: { 'tiktok_username' => 'maria.cnh' })
    conversation = create(:conversation, contact: contact,
                                         additional_attributes: { 'tiktok_kind' => 'comment', 'tiktok_comment_id' => 'c1',
                                                                  'tiktok_video_id' => 'v1', 'tiktok_video_title' => 'Placas',
                                                                  'tiktok_video_url' => 'https://www.tiktok.com/@gleicy.cnh/video/v1' })
    origin = described_class.from(conversation)

    expect(origin.label).to eq 'TikTok Comentário'
    expect(origin.field_label).to eq '💬 Comentário no post'
    expect(origin.open_url).to eq 'https://www.tiktok.com/tiktokstudio/comment'
    expect(origin.reply_context).to include(
      channel: 'tiktok', kind: 'comment', username: 'maria.cnh', mention: '@maria.cnh',
      comment_id: 'c1', video_id: 'v1', video_title: 'Placas',
      video_url: 'https://www.tiktok.com/@gleicy.cnh/video/v1',
      post_url: 'https://www.tiktok.com/@gleicy.cnh/video/v1',
      studio_url: 'https://www.tiktok.com/tiktokstudio/comment',
      open_url: 'https://www.tiktok.com/tiktokstudio/comment'
    )
  end

  it 'comentário com link guardado abre o comentário; DM segue conversa/perfil' do
    contact = create(:contact, additional_attributes: { 'tiktok_username' => 'maria.cnh' })
    comment = create(:conversation, contact: contact,
                                    additional_attributes: { 'tiktok_kind' => 'comment', 'tiktok_comment_id' => 'c1',
                                                             'tiktok_comment_url' => 'https://www.tiktok.com/tiktokstudio/comment?x=1' })
    dm = create(:conversation, contact: contact, additional_attributes: { 'tiktok_kind' => 'dm' })

    expect(described_class.from(comment).open_url).to eq 'https://www.tiktok.com/tiktokstudio/comment?x=1'
    expect(described_class.from(dm).field_label).to eq '✉️ DM'
    expect(described_class.from(dm).open_url).to eq 'https://www.tiktok.com/@maria.cnh'
  end

  it 'aceita aliases e @ no username; mensagem vence a conversa' do
    contact = create(:contact, additional_attributes: { 'username' => '@maria.cnh' })
    conversation = create(:conversation, contact: contact, additional_attributes: { 'kind' => 'dm' })
    message = create(:message, conversation: conversation, sender: contact,
                               additional_attributes: { 'tiktok_kind' => 'comment', 'comment_id' => 'c9' })
    origin = described_class.from(conversation, message)

    expect(origin.kind).to eq 'comment'
    expect(origin.mention).to eq '@maria.cnh'
    expect(origin.comment_id).to eq 'c9'
  end

  it 'sem tipo não inventa origem' do
    conversation = create(:conversation)
    origin = described_class.from(conversation)

    expect(origin.kind).to be_nil
    expect(origin.label).to be_nil
    expect(origin.reply_context).to be_nil
  end

  it 'resposta do ATTO carrega reply_context no webhook_data' do
    contact = create(:contact, name: 'Maria', additional_attributes: { 'tiktok_username' => 'maria.cnh' })
    conversation = create(:conversation, contact: contact,
                                         additional_attributes: { 'tiktok_kind' => 'comment', 'tiktok_comment_id' => 'c1',
                                                                  'tiktok_video_id' => 'v1' })
    reply = create(:message, conversation: conversation, message_type: :outgoing, content: '@maria.cnh cai sim!')

    expect(reply.webhook_data[:reply_context]).to include(
      channel: 'tiktok', kind: 'comment', mention: '@maria.cnh', comment_id: 'c1', video_id: 'v1'
    )
  end

  it 'mensagem de canal comum não ganha reply_context' do
    message = create(:message, message_type: :outgoing, content: 'Oi')

    expect(message.webhook_data).not_to have_key(:reply_context)
  end
end
