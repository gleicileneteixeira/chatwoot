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
end
