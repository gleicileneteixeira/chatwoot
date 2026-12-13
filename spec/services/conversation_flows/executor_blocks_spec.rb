require 'rails_helper'

RSpec.describe ConversationFlows::ExecutorService do
  let(:account) { create(:account) }
  let(:conversation) { create(:conversation, account: account, status: 'open') }
  let(:flow) { ConversationFlow.create!(account: account, name: 'Fluxo blocos', trigger_type: 'message_received') }
  let(:pipeline) { Pipeline.create!(account: account, name: 'Vendas') }
  let(:stage) { pipeline.stages.create!(account: account, name: 'Negociação', position: 1) }
  let!(:deal) do
    Deal.create!(account: account, pipeline: pipeline, stage: stage, contact: conversation.contact,
                 conversation: conversation, name: 'Negócio teste')
  end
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
    described_class.new(flow, conversation, deal: deal, variables: variables).start
    flow.runs.order(:created_at).last
  end

  it 'moves the lead to a custom column without changing status, then removes the mark' do
    column = account.lead_columns.create!(name: 'Aguardando retorno')
    add_step('start', 1)
    add_step('move_lead_column', 2, 'column' => "custom:#{column.id}")

    run_flow

    expect(conversation.reload.lead_column_id).to eq(column.id)
    expect(conversation.status).to eq('open')
  end

  it 'moves the lead to a fixed column changing status and clearing the mark' do
    column = account.lead_columns.create!(name: 'Follow-up')
    conversation.update!(lead_column: column)
    add_step('start', 1)
    add_step('move_lead_column', 2, 'column' => 'pending')

    run_flow

    expect(conversation.reload.status).to eq('pending')
    expect(conversation.lead_column_id).to be_nil
  end

  it 'wins the deal, creates a task and adds a participant' do
    agent = create(:user, account: account, role: 'agent')
    add_step('start', 1)
    add_step('create_deal_task', 2, 'title' => 'Ligar amanhã', 'due_in_hours' => 24)
    add_step('add_deal_participant', 3, 'agent_id' => agent.id)
    add_step('set_deal_priority', 4, 'priority' => 'high')
    add_step('win_deal', 5)

    run = run_flow

    expect(deal.reload.status).to eq('won')
    expect(deal.priority_level).to eq('high')
    expect(deal.participants).to include(agent)
    expect(deal.events.where(kind: 'activity').last.title).to eq('Ligar amanhã')
    expect(run.data['log'].map { |entry| entry['entry'] }.join).to include('Negócio ganho')
  end

  it 'loses the deal with a reason' do
    add_step('start', 1)
    add_step('lose_deal', 2, 'lost_reason' => 'Sem retorno')

    run_flow

    expect(deal.reload.status).to eq('lost')
    expect(deal.lost_reason).to eq('Sem retorno')
  end

  it 'runs an existing macro on the conversation' do
    macro = create(:macro, account: account, actions: [{ action_name: 'add_label', action_params: ['quente'] }])
    add_step('start', 1)
    add_step('run_macro', 2, 'macro_id' => macro.id)

    run = run_flow

    expect(conversation.reload.label_list).to include('quente')
    expect(run.data['log'].map { |entry| entry['entry'] }.join).to include('Macro executada')
  end

  it 'ai agent does not attend in the excluded stage' do
    add_step('start', 1)
    add_step('ai_agent', 2, 'agent_name' => 'Boas-vindas', 'prompt' => 'Cumprimente.',
                            'exclude_stage_id' => stage.id)

    run = run_flow('last_reply' => 'Oi')

    expect(sent).to be_empty
    expect(run.data['log'].map { |entry| entry['entry'] }.join).to include('não atende nesta fase')
  end

  it 'ai agent stops and transfers on the stop keyword' do
    agent = create(:user, account: account, role: 'agent')
    add_step('start', 1)
    add_step('ai_agent', 2, 'prompt' => 'Atenda.', 'stop_keyword' => 'atendente',
                            'transfer_agent_id' => agent.id)

    run_flow('last_reply' => 'Quero um atendente')

    expect(conversation.reload.assignee_id).to eq(agent.id)
    expect(sent).to be_empty
  end

  it 'sends media from the reusable library' do
    media = account.flow_media.new(name: 'Boas-vindas.ogg')
    media.file.attach(io: StringIO.new('audio'), filename: 'boas-vindas.ogg', content_type: 'audio/ogg')
    media.save!
    add_step('start', 1)
    add_step('send_audio', 2, 'flow_media_id' => media.id)

    run = run_flow

    expect(sent.last[:attachments].first.id).to eq(media.file.blob.id)
    expect(run.data['log'].map { |entry| entry['entry'] }.join).to include('Mídia da biblioteca')
  end
end

RSpec.describe ConversationFlow do
  it 'accepts the new triggers and matches the lead column filter' do
    account = create(:account)
    flow = described_class.new(account: account, name: 'T', trigger_type: 'lead_column_changed',
                               trigger_config: { 'lead_column_id' => 7 })
    expect(flow).to be_valid
    expect(flow.trigger_matches?(lead_column_id: 7)).to be(true)
    expect(flow.trigger_matches?(lead_column_id: 8)).to be(false)

    flow.trigger_type = 'deal_task_overdue'
    expect(flow).to be_valid
  end

  it 'accepts the new blocks' do
    %w[move_lead_column remove_lead_column win_deal lose_deal create_deal_task
       add_deal_participant assign_deal_agent set_deal_priority apply_sla
       set_conversation_priority run_macro].each do |block|
      expect(ConversationFlowStep::BLOCK_TYPES).to include(block)
    end
  end
end
