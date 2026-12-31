# frozen_string_literal: true

require 'rails_helper'

RSpec.describe ConversationBuilder do
  it 'caixa travada: comentário não cai na conversa DM e separa por comment_id' do
    inbox = create(:inbox, lock_to_single_conversation: true)
    contact_inbox = create(:contact_inbox, inbox: inbox)
    dm = create(:conversation, inbox: inbox, contact: contact_inbox.contact, contact_inbox: contact_inbox,
                               additional_attributes: { 'tiktok_kind' => 'dm', 'tiktok_username' => 'maria.cnh' })

    comment = described_class.new(
      contact_inbox: contact_inbox,
      params: { additional_attributes: { 'tiktok_kind' => 'comment', 'tiktok_username' => 'maria.cnh',
                                         'tiktok_comment_id' => 'c1' } }
    ).perform
    expect(comment.id).not_to eq dm.id

    again = described_class.new(
      contact_inbox: contact_inbox,
      params: { additional_attributes: { 'tiktok_kind' => 'comment', 'tiktok_comment_id' => 'c1' } }
    ).perform
    expect(again.id).to eq comment.id

    other = described_class.new(
      contact_inbox: contact_inbox,
      params: { additional_attributes: { 'tiktok_kind' => 'comment', 'tiktok_comment_id' => 'c2' } }
    ).perform
    expect(other.id).not_to eq comment.id
  end
end
