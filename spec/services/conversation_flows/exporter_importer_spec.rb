require 'rails_helper'

# Exportar/importar fluxo como arquivo portátil: sem token, caixa
# nem ids internos; ligações por ref; importado nasce inativo, com
# nome único e avisos do que ajustar.
RSpec.describe 'conversation flow export/import' do
  let(:account) { create(:account) }
  let(:flow) do
    ConversationFlow.create!(
      account: account, name: 'Boas-vindas', trigger_type: 'message_received',
      trigger_config: {
        'keywords' => ['oi'], 'exit_keywords' => ['humano'], 'stage_id' => 5,
        'message_kind' => 'text', 'media_types' => ['audio'],
        'schedule' => { 'days' => [1, 2], 'start' => '09:00', 'end' => '18:00' },
        'audience' => { 'include_phones' => ['5511999'], 'assignee_mode' => 'specific', 'assignee_id' => 42 }
      }
    )
  end

  before do
    start = flow.steps.create!(block_type: 'start', position: 1, config: {})
    assign = flow.steps.create!(block_type: 'assign_agent', position: 2, config: { 'agent_id' => 7 })
    wait = flow.steps.create!(block_type: 'wait_reply', position: 3,
                               config: { 'timeout_action' => 'go_to_step', 'timeout_next_step_id' => assign.id })
    switch = flow.steps.create!(block_type: 'switch', position: 4,
                                 config: { 'source' => 'received',
                                           'cases' => [{ 'operator' => 'contains', 'value' => 'oi', 'next_step_id' => assign.id }] })
    start.update!(next_step: wait)
    switch.update!(next_step: assign)
  end

  it 'exports the portable format without internal ids or token' do
    exported = ConversationFlows::ExporterService.new(flow).perform
    json = exported.to_json

    expect(exported[:format]).to eq('chatwoot_flow')
    expect(exported[:version]).to eq(1)
    expect(json).not_to match(/agent_id|stage_id|assignee_id|webhook_token|inbox_id/)
    expect(exported[:flow][:trigger_config]['exit_keywords']).to eq(['humano'])
    expect(exported[:flow][:trigger_config]['message_kind']).to eq('text')
    expect(exported[:flow][:trigger_config]['schedule']['start']).to eq('09:00')
    expect(exported[:flow][:trigger_config]['audience']['assignee_mode']).to eq('specific')
  end

  it 'exports links, switch cases and timeout target as refs' do
    steps = ConversationFlows::ExporterService.new(flow).perform[:flow][:steps]

    expect(steps[0][:next_ref]).to eq('step_3')
    expect(steps[2][:config]['timeout_next_ref']).to eq('step_2')
    expect(steps[3][:config]['cases'][0]['next_ref']).to eq('step_2')
  end

  it 'imports the whole exported file as an inactive flow with a unique name and warnings' do
    exported = ConversationFlows::ExporterService.new(flow).perform
    result = ConversationFlows::ImporterService.new(account: account, payload: exported.deep_stringify_keys).perform

    expect(result.flow.name).to eq('Boas-vindas (importado)')
    expect(result.flow.active).to be(false)
    expect(result.flow.inbox_id).to be_nil
    expect(result.flow.trigger_config['exit_keywords']).to eq(['humano'])
    expect(result.flow.steps.count).to eq(4)
    expect(result.flow.steps.first.next_step.position).to eq(3)
    expect(result.warnings.join).to include('inativo')
    expect(result.warnings.join).to include('Caixa de entrada')
    expect(result.warnings.join).to include('assign_agent')
    expect(result.warnings.join).to include('atendente de novo')
  end

  it 'rejects unknown block types without creating anything' do
    payload = { 'flow' => { 'name' => 'X', 'trigger_type' => 'manual',
                            'steps' => [{ 'ref' => 'a', 'block_type' => 'bloco_maluco', 'position' => 1, 'config' => {} }] } }

    expect do
      ConversationFlows::ImporterService.new(account: account, payload: payload).perform
    end.to raise_error(ConversationFlows::PortableFlow::InvalidInput, /bloco_maluco/)
    expect(account.conversation_flows.count).to eq(1)
  end

  it 'imports a package with several flows at once, all inactive' do
    exported = ConversationFlows::ExporterService.new(flow).perform.deep_stringify_keys
    second = exported['flow'].merge('name' => 'Segundo fluxo')
    result = ConversationFlows::ImporterService.new(
      account: account, payload: { 'format' => 'chatwoot_flow', 'version' => 1, 'flows' => [exported['flow'], second] }
    ).perform

    expect(result.flows.map(&:name)).to eq(['Boas-vindas (importado)', 'Segundo fluxo'])
    expect(result.flows.map(&:active)).to eq([false, false])
    expect(result.flow).to eq(result.flows.first)
  end

  it 'creates nothing when one flow in the package is invalid' do
    exported = ConversationFlows::ExporterService.new(flow).perform.deep_stringify_keys
    broken = { 'name' => 'Quebrado', 'trigger_type' => 'manual',
               'steps' => [{ 'ref' => 'a', 'block_type' => 'bloco_maluco', 'position' => 1, 'config' => {} }] }

    expect do
      ConversationFlows::ImporterService.new(
        account: account, payload: { 'flows' => [exported['flow'], broken] }
      ).perform
    end.to raise_error(ConversationFlows::PortableFlow::InvalidInput, /bloco_maluco/)
    expect(account.conversation_flows.count).to eq(1)
  end

  it 'rejects unknown trigger types' do
    payload = { 'flow' => { 'name' => 'X', 'trigger_type' => 'gatilho_maluco',
                            'steps' => [{ 'ref' => 'a', 'block_type' => 'start', 'position' => 1, 'config' => {} }] } }

    expect do
      ConversationFlows::ImporterService.new(account: account, payload: payload).perform
    end.to raise_error(ConversationFlows::PortableFlow::InvalidInput, /gatilho_maluco/)
  end
end
