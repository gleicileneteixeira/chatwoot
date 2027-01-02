require 'rails_helper'

# Pacote 45: fluxo em caixa TikTok — trava de 150 caracteres com
# falha visível (nunca corta calado), botões/lista como texto
# numerado e aviso de áudio/anexo não confirmado.
RSpec.describe 'Fluxo TikTok limite 150 (pacote 45)' do
  let(:account) { create(:account) }
  let(:channel) { Channel::TiktokLite.create!(account: account, webhook_url: 'http://example.com') }
  let(:inbox) { create(:inbox, channel: channel, account: account) }
  let(:conversation) { create(:conversation, account: account, inbox: inbox) }
  let(:flow) { ConversationFlow.create!(account: account, name: 'TikTok 150', trigger_type: 'manual', inbox: inbox) }
  let(:sent) { [] }

  before do
    builder = instance_double(Messages::MessageBuilder)
    allow(builder).to receive(:perform) { true }
    allow(Messages::MessageBuilder).to receive(:new) do |_sender, _conversation, params|
      sent << params
      builder
    end
    flow.steps.create!(block_type: 'start', position: 1, config: {})
  end

  def add_step(block_type, position, config = {})
    flow.steps.create!(block_type: block_type, position: position, config: config)
  end

  def public_sent
    sent.reject { |params| params[:private] }
  end

  def private_notes
    sent.select { |params| params[:private] }.map { |params| params[:content] }.join("\n")
  end

  it 'sends text up to 150 characters' do
    add_step('send_text', 2, 'text' => 'a' * 150)
    run = ConversationFlows::ExecutorService.new(flow, conversation).start
    expect(public_sent.map { |p| p[:content] }).to eq(['a' * 150])
    expect(run.status).to eq('completed')
  end

  it 'fails visibly above 150, sends nothing and never truncates' do
    add_step('send_text', 2, 'text' => 'a' * 151)
    run = ConversationFlows::ExecutorService.new(flow, conversation).start
    expect(public_sent).to be_empty
    expect(run.status).to eq('failed')
    expect(run.data['log'].map { |entry| entry['entry'] }.join).to include('151 caracteres')
    expect(private_notes).to include('nada foi enviado e nada foi cortado')
  end

  it 'sends buttons as numbered text on TikTok, within the 150 limit' do
    add_step('send_buttons', 2,
             'text' => 'Como posso ajudar?', 'wait_reply' => false,
             'options' => [{ 'title' => 'Preço' }, { 'title' => 'Falar com atendente' }])
    run = ConversationFlows::ExecutorService.new(flow, conversation).start
    expect(public_sent.last[:content]).to eq("Como posso ajudar?\n1. Preço\n2. Falar com atendente")
    expect(run.data['log'].map { |entry| entry['entry'] }.join).to include('texto numerado')
  end

  it 'fails visibly when numbered buttons pass 150 on TikTok' do
    add_step('send_buttons', 2,
             'text' => 'x' * 140, 'wait_reply' => false,
             'options' => [{ 'title' => 'Opção bem longa aqui' }])
    run = ConversationFlows::ExecutorService.new(flow, conversation).start
    expect(public_sent).to be_empty
    expect(run.status).to eq('failed')
  end

  it 'warns visibly that audio is not confirmed on TikTok' do
    media = account.flow_media.new(name: 'audio-teste.ogg')
    media.file.attach(io: StringIO.new('fake-audio'), filename: 'a.ogg', content_type: 'audio/ogg')
    media.save!
    add_step('send_audio', 2, 'flow_media_id' => media.id)
    run = ConversationFlows::ExecutorService.new(flow, conversation).start
    expect(run.data['log'].map { |entry| entry['entry'] }.join).to include('não confirmado neste canal')
    expect(private_notes).to include('ainda não está confirmada')
  end
end
