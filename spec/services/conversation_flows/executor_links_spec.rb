require 'rails_helper'

RSpec.describe ConversationFlows::ExecutorService do
  let(:account) { create(:account) }
  let(:conversation) { create(:conversation, account: account) }
  let(:flow) { ConversationFlow.create!(account: account, name: 'Fluxo teste', trigger_type: 'message_received') }
  let(:sent) { [] }

  before do
    builder = instance_double(Messages::MessageBuilder)
    allow(builder).to receive(:perform) { true }
    allow(Messages::MessageBuilder).to receive(:new) do |_sender, _conversation, params|
      sent << params
      builder
    end
  end

  def add_step(block_type, position, config = {})
    flow.steps.create!(block_type: block_type, position: position, config: config)
  end

  def run_flow(variables = {})
    described_class.new(flow, conversation, variables: variables).start
    flow.runs.order(:created_at).last
  end

  it 'follows the manual link instead of the block order and logs it' do
    start = add_step('start', 1)
    add_step('send_text', 2, 'text' => 'pulado')
    target = add_step('send_text', 3, 'text' => 'destino da linhazinha')
    start.update!(next_step: target)

    run = run_flow

    expect(sent.map { |params| params[:content] }).to eq(['destino da linhazinha'])
    expect(run.data['log'].map { |entry| entry['entry'] }.join).to include('Ligação manual')
  end

  it 'keeps the old order when there is no manual link' do
    add_step('start', 1)
    add_step('send_text', 2, 'text' => 'um')
    add_step('send_text', 3, 'text' => 'dois')

    run_flow

    expect(sent.map { |params| params[:content] }).to eq(%w[um dois])
  end

  it 'ends the flow where the link was deleted (no_next)' do
    add_step('start', 1, 'no_next' => true)
    add_step('send_text', 2, 'text' => 'não chega')

    run = run_flow

    expect(sent).to be_empty
    expect(run.status).to eq('completed')
  end

  it 'checks starts_with, ends_with and not_contains on the received message' do
    add_step('start', 1)
    condition = add_step('condition', 2, 'operator' => 'starts_with', 'value' => 'quero', 'source' => 'received')
    yes = add_step('send_text', 3, 'text' => 'sim')
    no = add_step('send_text', 4, 'text' => 'não')
    condition.update!(true_step: yes, false_step: no)
    yes.update!(config: { 'text' => 'sim', 'no_next' => true })

    run_flow('last_reply' => 'Quero o preço')

    expect(sent.map { |params| params[:content] }).to eq(['sim'])
  end

  it 'checks the sent message when the condition source is sent' do
    add_step('start', 1)
    add_step('send_text', 2, 'text' => 'Seu boleto vence amanhã')
    condition = add_step('condition', 3, 'operator' => 'ends_with', 'value' => 'amanhã', 'source' => 'sent')
    yes = add_step('send_text', 4, 'text' => 'bateu')
    condition.update!(true_step: yes, false_step: nil)
    condition.config['false_no_next'] = true
    condition.save!

    run_flow

    expect(sent.map { |params| params[:content] }).to eq(['Seu boleto vence amanhã', 'bateu'])
  end

  it 'switch case with deleted link ends the flow' do
    add_step('start', 1)
    add_step('switch', 2, 'source' => 'received',
                           'cases' => [{ 'operator' => 'not_contains', 'value' => 'pix', 'no_next' => true }])
    add_step('send_text', 3, 'text' => 'não chega')

    run_flow('last_reply' => 'boleto')

    expect(sent).to be_empty
  end

  it 'sends numbered text fallback when the inbox is not WhatsApp' do
    add_step('start', 1)
    add_step('send_buttons', 2, 'text' => 'Escolha:', 'wait_reply' => false,
                                 'options' => [{ 'title' => 'Preço' }, { 'title' => 'Prazo' }])

    run = run_flow

    expect(sent.last[:content]).to include("1. Preço\n2. Prazo")
    expect(run.data['log'].map { |entry| entry['entry'] }.join).to include('texto numerado')
  end

  it 'sends input_select buttons on a WhatsApp inbox and waits for the choice' do
    whatsapp_inbox = create(:inbox, account: account, channel: create(:channel_whatsapp, account: account))
    wa_conversation = create(:conversation, account: account, inbox: whatsapp_inbox)
    add_step('start', 1)
    add_step('send_list', 2, 'text' => 'Escolha:', 'field' => 'escolha',
                             'options' => [{ 'title' => 'Preço' }, { 'title' => 'Prazo' }])

    described_class.new(flow, wa_conversation).start
    run = flow.runs.order(:created_at).last

    expect(sent.last[:content_type]).to eq('input_select')
    expect(sent.last[:content_attributes][:interactive_type]).to eq('list')
    expect(sent.last[:content_attributes][:items].map { |item| item['title'] }).to eq(%w[Preço Prazo])
    expect(run.status).to eq('waiting')

    described_class.new(flow, wa_conversation, run: run).resume('Preço')
    expect(run.reload.data['escolha']).to eq('Preço')
  end
end

RSpec.describe ConversationFlow do
  it 'trigger matches ends_with and not_contains' do
    account = create(:account)
    flow = described_class.new(account: account, name: 'T', trigger_type: 'message_sent',
                               trigger_config: { 'keywords' => ['obrigado'], 'keyword_operator' => 'ends_with' })
    expect(flow.trigger_matches?(message: instance_double(Message, content: 'Muito obrigado'))).to be(true)
    expect(flow.trigger_matches?(message: instance_double(Message, content: 'Obrigado pela ajuda'))).to be(false)

    flow.trigger_config = { 'keywords' => ['spam'], 'keyword_operator' => 'not_contains' }
    expect(flow.trigger_matches?(message: instance_double(Message, content: 'Oi, tudo bem?'))).to be(true)
    expect(flow.trigger_matches?(message: instance_double(Message, content: 'isso é spam'))).to be(false)
  end
end
