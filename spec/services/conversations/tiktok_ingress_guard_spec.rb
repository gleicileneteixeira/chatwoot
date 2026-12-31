require 'rails_helper'

RSpec.describe Conversations::TiktokIngressGuard do
  it 'reconhece aviso de leitura do robô' do
    expect(described_class.robot_notice?('ATTO: leu lista de conversas 00:15:54')).to be(true)
    expect(described_class.robot_notice?('00:15:54: ATTO: leu lista de conversas 00:15:54')).to be(true)
  end

  it 'não marca mensagem de pessoa como aviso' do
    expect(described_class.robot_notice?('Oi, quero saber do kit')).to be(false)
    expect(described_class.robot_notice?('Li a lista de conversas da aula')).to be(false)
  end

  it 'identificador só vem dos campos do contrato' do
    expect(described_class.identifier_present?({ 'tiktok_username' => 'maria.cnh' })).to be(true)
    expect(described_class.identifier_present?({ 'tiktok_chat_id' => 'chat-1' })).to be(true)
    expect(described_class.identifier_present?({ 'social_profiles' => { 'tiktok' => 'maria.cnh' } })).to be(true)
    expect(described_class.identifier_present?({ 'name' => 'Ooiii' })).to be(false)
    expect(described_class.identifier_present?(nil, {})).to be(false)
  end
  it 'comentário sem comment_id não entra; DM não é afetada' do
    expect(described_class.comment_without_id?({ 'tiktok_kind' => 'comment', 'tiktok_username' => 'maria.cnh' })).to be(true)
    expect(described_class.comment_without_id?({ 'tiktok_kind' => 'comment', 'tiktok_comment_id' => 'c1' })).to be(false)
    expect(described_class.comment_without_id?({ 'tiktok_kind' => 'dm' })).to be(false)
  end

  it 'DM e comentário não se misturam; outro comment_id também não' do
    dm = { 'tiktok_kind' => 'dm' }
    comment = { 'tiktok_kind' => 'comment', 'tiktok_comment_id' => 'c1' }
    other = { 'tiktok_kind' => 'comment', 'tiktok_comment_id' => 'c2' }
    expect(described_class.kind_mismatch?(dm, comment)).to be(true)
    expect(described_class.kind_mismatch?(comment, dm)).to be(true)
    expect(described_class.kind_mismatch?(comment, other)).to be(true)
    expect(described_class.kind_mismatch?(comment, comment)).to be(false)
    expect(described_class.kind_mismatch?(dm, dm)).to be(false)
  end
end
