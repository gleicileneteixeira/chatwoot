require 'rails_helper'

RSpec.describe AiHub::RescueService do
  let(:account) { create(:account) }
  let(:inbox) { create(:inbox, account: account) }
  let(:conversation) { create(:conversation, account: account, inbox: inbox, status: :open) }
  let(:config) do
    AiRescueConfig.create!(account: account, inbox: inbox, enabled: true, wait_minutes: 30,
                           strict_knowledge: true, history_limit: 10)
  end
  let(:sent) { [] }

  before do
    builder = instance_double(Messages::MessageBuilder)
    allow(builder).to receive(:perform) { instance_double(Message, id: 999) }
    allow(Messages::MessageBuilder).to receive(:new) do |_sender, _conversation, params|
      sent << params
      builder
    end
    config.ai_knowledge_documents.create!(
      account: account, name: 'tabela.txt', status: 'ready',
      content: 'O horário de atendimento é das 9h às 18h, de segunda a sexta.'
    )
    conversation.messages.create!(account: account, inbox: inbox, message_type: :incoming,
                                  content: 'Qual o horário de atendimento?', created_at: 40.minutes.ago)
    conversation.update!(waiting_since: 40.minutes.ago)
  end

  it 'answers from the knowledge base after the wait time and logs it' do
    allow(AiHub::Router).to receive(:chat)
      .and_return(message: 'Atendemos das 9h às 18h.', model: 'modelo-gratis')

    described_class.new(config).perform

    expect(sent.first[:content]).to include('9h às 18h')
    expect(sent.first[:content_attributes][:ai_rescue]).to be(true)
    expect(AiRescueLog.last.status).to eq('answered')
  end

  it 'does not answer again when a human already replied' do
    conversation.messages.create!(account: account, inbox: inbox, message_type: :outgoing,
                                  content: 'Oi!', created_at: 5.minutes.ago)
    expect(AiHub::Router).not_to receive(:chat)

    described_class.new(config).perform

    expect(sent).to be_empty
  end

  it 'stays silent (or fallback) when nothing relevant is in the base' do
    conversation.messages.create!(account: account, inbox: inbox, message_type: :incoming,
                                  content: 'Vocês vendem foguete espacial?', created_at: 35.minutes.ago)
    expect(AiHub::Router).not_to receive(:chat)

    described_class.new(config).perform

    expect(sent).to be_empty
    expect(AiRescueLog.last.status).to eq('skipped')
  end

  it 'extracts csv and sheets export url' do
    expect(AiHub::KnowledgeExtractor.extract("produto,valor\nConsórcio,100\n", 't.csv'))
      .to include('Consórcio | 100')
    expect(AiHub::KnowledgeExtractor.sheets_export_url('https://docs.google.com/spreadsheets/d/abc123/edit#gid=7'))
      .to eq('https://docs.google.com/spreadsheets/d/abc123/export?format=csv&gid=7')
  end
end
