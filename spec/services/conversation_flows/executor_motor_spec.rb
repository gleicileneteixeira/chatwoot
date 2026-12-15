require 'rails_helper'

RSpec.describe ConversationFlows::ExecutorService do
  let(:account) { create(:account) }
  let(:conversation) { create(:conversation, account: account) }
  let(:flow) { ConversationFlow.create!(account: account, name: 'Fluxo motor', trigger_type: 'message_received') }
  let(:sent) { [] }

  before do
    builder = instance_double(Messages::MessageBuilder)
    allow(builder).to receive(:perform) { true }
    allow(Messages::MessageBuilder).to receive(:new) do |_sender, _conversation, params|
      sent << params
      builder
    end
  end

  def add_step(block_type, position, config = {}, target_flow = flow)
    target_flow.steps.create!(block_type: block_type, position: position, config: config)
  end

  def run_flow(variables = {}, target_flow = flow, target_conversation = conversation)
    described_class.new(target_flow, target_conversation, variables: variables).start
    target_flow.runs.order(:created_at).last
  end

  # Condição isolada num fluxo/conversa novos; devolve 'sim' ou 'não'.
  def condition_outcome(config, variables = {})
    target_flow = ConversationFlow.create!(account: account, name: "Cond #{SecureRandom.hex(4)}", trigger_type: 'manual')
    target_conversation = create(:conversation, account: account, contact: conversation.contact)
    add_step('start', 1, {}, target_flow)
    condition = add_step('condition', 2, config, target_flow)
    yes = add_step('send_text', 3, { 'text' => 'sim', 'no_next' => true }, target_flow)
    no = add_step('send_text', 4, { 'text' => 'não', 'no_next' => true }, target_flow)
    condition.update!(true_step: yes, false_step: no)
    sent.clear
    run_flow(variables, target_flow, target_conversation)
    sent.map { |params| params[:content] }.last
  end

  def stub_now(utc_time)
    allow(Time).to receive(:current).and_return(utc_time)
  end

  describe 'variáveis automáticas {{saudacao}} e {{hora}}' do
    it 'uses America/Sao_Paulo when the account has no timezone' do
      stub_now(Time.utc(2026, 12, 15, 12, 30)) # 09:30 em São Paulo
      add_step('start', 1)
      add_step('send_text', 2, 'text' => '{{saudacao}}, são {{hora}} ({{greeting}}/{{time}})')

      run_flow

      expect(sent.last[:content]).to eq('Bom dia, são 09:30 (Bom dia/09:30)')
    end

    it 'uses the account reporting_timezone and the afternoon/evening greetings' do
      account.update!(reporting_timezone: 'America/New_York')
      stub_now(Time.utc(2026, 12, 15, 20, 15)) # 15:15 em Nova York
      add_step('start', 1)
      add_step('send_text', 2, 'text' => '{{saudacao}} {{hora}}')

      run_flow

      expect(sent.last[:content]).to eq('Boa tarde 15:15')
    end

    it 'greets Boa noite at night and works as a condition value' do
      stub_now(Time.utc(2026, 12, 16, 2, 0)) # 23:00 em São Paulo
      outcome = condition_outcome({ 'source' => 'received', 'operator' => 'equals', 'value' => '{{saudacao}}' },
                                  'last_reply' => 'boa noite')

      expect(outcome).to eq('sim')
    end
  end

  describe 'condição com fontes e operadores novos' do
    before { conversation.contact.update!(name: 'Ana Souza', email: 'ana@exemplo.com', phone_number: '+5511999990000',
                                           custom_attributes: { 'cidade' => 'São Paulo', 'limite' => '1500' }) }

    it 'reads contact name, phone, email and custom attribute' do
      expect(condition_outcome({ 'source' => 'contact_name', 'operator' => 'starts_with', 'value' => 'ana' })).to eq('sim')
      expect(condition_outcome({ 'source' => 'contact_phone', 'operator' => 'ends_with', 'value' => '0000' })).to eq('sim')
      expect(condition_outcome({ 'source' => 'contact_email', 'operator' => 'not_equals', 'value' => 'outra@exemplo.com' })).to eq('sim')
      expect(condition_outcome({ 'source' => 'contact_custom', 'field' => 'cidade', 'operator' => 'equals',
                                 'value' => 'são paulo' })).to eq('sim')
      expect(condition_outcome({ 'source' => 'contact_custom', 'field' => 'limite', 'operator' => 'greater_than',
                                 'value' => '1000' })).to eq('sim')
    end

    it 'reads a captured variable and compares numbers with comma decimal' do
      outcome = condition_outcome({ 'source' => 'variable', 'field' => 'valor', 'operator' => 'greater_or_equal', 'value' => '2500,50' },
                                  'valor' => '2500,50')

      expect(outcome).to eq('sim')
    end

    it 'supports empty/not_empty ignoring the value' do
      expect(condition_outcome({ 'source' => 'variable', 'field' => 'nada', 'operator' => 'empty', 'value' => 'x' })).to eq('sim')
      expect(condition_outcome({ 'source' => 'contact_name', 'operator' => 'not_empty' })).to eq('sim')
      expect(condition_outcome({ 'source' => 'contact_name', 'operator' => 'empty' })).to eq('não')
    end

    it 'compares the current hour as HH:MM' do
      stub_now(Time.utc(2026, 12, 15, 12, 30)) # 09:30 em São Paulo

      expect(condition_outcome({ 'source' => 'hour', 'operator' => 'greater_or_equal', 'value' => '09:00' })).to eq('sim')
      expect(condition_outcome({ 'source' => 'hour', 'operator' => 'less_than', 'value' => '09:00' })).to eq('não')
      expect(condition_outcome({ 'source' => 'hour', 'operator' => 'equals', 'value' => '{{hora}}' })).to eq('sim')
    end

    it 'keeps old flows intact: no source means received, no operator means contains' do
      expect(condition_outcome({ 'value' => 'pix' }, 'last_reply' => 'Quero pagar no PIX')).to eq('sim')
    end

    it 'logs source, operator, value and result without the contact data' do
      add_step('start', 1)
      condition = add_step('condition', 2, 'source' => 'contact_custom', 'field' => 'cidade',
                                           'operator' => 'equals', 'value' => 'Rio')
      yes = add_step('send_text', 3, 'text' => 'sim', 'no_next' => true)
      no = add_step('send_text', 4, 'text' => 'não', 'no_next' => true)
      condition.update!(true_step: yes, false_step: no)

      run = run_flow
      log = run.data['log'].map { |entry| entry['entry'] }.join("\n")

      expect(log).to include('Condição (contact_custom:cidade equals "Rio"): não.')
      expect(log).not_to include('São Paulo')
    end
  end

  describe 'switch com fonte por caso' do
    it 'inherits the block source and lets a case override it' do
      conversation.contact.update!(custom_attributes: { 'cidade' => 'São Paulo' })
      add_step('start', 1)
      switch = add_step('switch', 2, 'source' => 'received',
                                     'cases' => [
                                       { 'source' => 'contact_custom', 'field' => 'cidade', 'operator' => 'equals',
                                         'value' => 'Rio' },
                                       { 'operator' => 'contains', 'value' => 'pix' }
                                     ])
      rio = add_step('send_text', 3, 'text' => 'rio', 'no_next' => true)
      pix = add_step('send_text', 4, 'text' => 'pix', 'no_next' => true)
      switch.config['cases'][0]['next_step_id'] = rio.id
      switch.config['cases'][1]['next_step_id'] = pix.id
      switch.save!

      run = run_flow('last_reply' => 'quero pix')

      expect(sent.map { |params| params[:content] }).to eq(['pix'])
      expect(run.data['log'].map { |entry| entry['entry'] }.join).to include('Switch caso 2 bateu (recebida contains "pix")')
    end
  end

  describe 'bloco read_json' do
    it 'reads a nested path with a numeric index into the target variable' do
      add_step('start', 1)
      add_step('read_json', 2, 'source_variable' => 'dados', 'path' => 'itens.0.nome', 'field' => 'produto')
      add_step('send_text', 3, 'text' => 'Produto: {{produto}}')

      run_flow('dados' => '{"itens":[{"nome":"Consórcio"}]}')

      expect(sent.last[:content]).to eq('Produto: Consórcio')
    end

    it 'saves a hash value as JSON and reads from a hash variable' do
      add_step('start', 1)
      add_step('read_json', 2, 'source_variable' => 'dados', 'path' => 'cliente', 'field' => 'cliente_json')
      add_step('send_text', 3, 'text' => '{{cliente_json}}')

      run_flow('dados' => { 'cliente' => { 'nome' => 'Ana' } })

      expect(sent.last[:content]).to eq('{"nome":"Ana"}')
    end

    it 'logs a visible error and keeps going on a missing path or invalid JSON' do
      add_step('start', 1)
      add_step('read_json', 2, 'source_variable' => 'dados', 'path' => 'cliente.nome', 'field' => 'nome')
      add_step('send_text', 3, 'text' => 'continua')

      run = run_flow('dados' => 'não é json')

      expect(sent.map { |params| params[:content] }).to eq(['continua'])
      expect(run.status).to eq('completed')
      expect(run.data['log'].map { |entry| entry['entry'] }.join).to include('não é um JSON válido')
      expect(run.data).not_to have_key('nome')
    end

    it 'is a valid block type' do
      expect(ConversationFlowStep::BLOCK_TYPES).to include('read_json')
    end
  end

  describe 'palavra-chave de saída (humano assume)' do
    let(:agent) { create(:user, account: account, role: 'agent') }

    before do
      flow.update!(trigger_config: { 'exit_keywords' => ['atendente', 'atenção humana'],
                                     'exit_assign_agent_id' => agent.id })
      add_step('start', 1)
      add_step('capture_input', 2, 'field' => 'resposta')
      add_step('send_text', 3, 'text' => 'não chega')
    end

    it 'ends the run, assigns the agent, leaves a private note and does not run the next blocks' do
      run = run_flow
      expect(run.status).to eq('waiting')
      sent.clear

      described_class.new(flow, conversation, run: run).resume('Quero um ATENDENTE, por favor')

      expect(run.reload.status).to eq('completed')
      expect(run.data['human_handoff']).to be(true)
      expect(conversation.reload.assignee_id).to eq(agent.id)
      expect(sent.map { |params| params[:content] }.join).not_to include('não chega')
      expect(sent.last[:private]).to be(true)
      expect(sent.last[:content]).to include('pediu atendimento humano')
      expect(run.data['log'].map { |entry| entry['entry'] }.join).to include('bot encerrado e humano chamado')
    end

    it 'matches without accent and the ended run does not resume' do
      run = run_flow

      described_class.new(flow, conversation, run: run).resume('preciso de atencao humana')
      expect(run.reload.status).to eq('completed')

      sent.clear
      described_class.new(flow, conversation, run: run).resume('oi, voltou?')
      expect(sent).to be_empty
    end

    it 'resumes normally when the reply has no exit keyword' do
      run = run_flow

      described_class.new(flow, conversation, run: run).resume('pode continuar')

      expect(run.reload.status).to eq('completed')
      expect(run.data['resposta']).to eq('pode continuar')
      expect(sent.map { |params| params[:content] }).to include('não chega')
    end
  end

  describe 'aliases da UI e nota de satisfação' do
    before { conversation.contact.update!(custom_attributes: { 'cidade' => 'São Paulo' }) }

    it 'accepts contact_custom_attribute and current_time sources' do
      stub_now(Time.utc(2026, 12, 15, 12, 30)) # 09:30 em São Paulo

      expect(condition_outcome({ 'source' => 'contact_custom_attribute', 'field' => 'cidade',
                                 'operator' => 'equals', 'value' => 'são paulo' })).to eq('sim')
      expect(condition_outcome({ 'source' => 'current_time', 'operator' => 'greater_than_or_equal',
                                 'value' => '09:00' })).to eq('sim')
      expect(condition_outcome({ 'source' => 'current_time', 'operator' => 'less_than_or_equal',
                                 'value' => '09:00' })).to eq('não')
    end

    it 'accepts is_empty/is_not_empty operators' do
      expect(condition_outcome({ 'source' => 'variable', 'field' => 'nada', 'operator' => 'is_empty' })).to eq('sim')
      expect(condition_outcome({ 'source' => 'contact_name', 'operator' => 'is_not_empty' })).to eq('sim')
    end

    it 'reads the leading number of a satisfaction answer against a pure number' do
      expect(condition_outcome({ 'source' => 'variable', 'field' => 'nota',
                                 'operator' => 'greater_than_or_equal', 'value' => '4' },
                               'nota' => '5 - Excelente')).to eq('sim')
      expect(condition_outcome({ 'source' => 'variable', 'field' => 'nota',
                                 'operator' => 'less_than', 'value' => '4' },
                               'nota' => '5 - Excelente')).to eq('não')
    end
  end

  describe 'filtro de público (audience)' do
    before do
      conversation.contact.update!(phone_number: '+5511999990000', custom_attributes: { 'cidade' => 'São Paulo' })
      add_step('start', 1)
      add_step('send_text', 2, 'text' => 'oi')
    end

    def run_with_audience(audience, variables = {})
      flow.update!(trigger_config: { 'audience' => audience })
      run_flow(variables)
    end

    it 'blocks an excluded phone (with or without DDI 55) with a visible finished run and sends nothing' do
      run = run_with_audience({ 'exclude_phones' => ['11999990000'] })

      expect(sent).to be_empty
      expect(run.status).to eq('completed')
      expect(run.data['audience_filtered']).to be(true)
      expect(run.data['log'].map { |entry| entry['entry'] }.join)
        .to include('Não rodou: filtro de público (telefone na lista de exclusão).')
    end

    it 'exclude wins over include, and include lists require a match' do
      run = run_with_audience({ 'include_phones' => ['+55 11 99999-0000'], 'exclude_phones' => ['5511999990000'] })
      expect(run.data['audience_filtered']).to be(true)

      run = run_with_audience({ 'include_phones' => ['5511888880000'] })
      expect(run.data['log'].map { |entry| entry['entry'] }.join).to include('telefone fora da lista de inclusão')
    end

    it 'looks at contact and conversation labels' do
      conversation.add_labels(['vip'])

      run = run_with_audience({ 'include_labels' => ['VIP'] })
      expect(sent.map { |params| params[:content] }).to eq(['oi'])
      expect(run.data['audience_filtered']).to be_nil

      sent.clear
      run = run_with_audience({ 'exclude_labels' => ['vip'] })
      expect(sent).to be_empty
      expect(run.data['audience_filtered']).to be(true)
    end

    it 'checks the custom attribute in include and exclude modes' do
      run = run_with_audience({ 'custom_attribute' => { 'key' => 'cidade', 'mode' => 'include',
                                                        'operator' => 'equals', 'value' => 'Rio' } })
      expect(run.data['log'].map { |entry| entry['entry'] }.join).to include('atributo cidade fora da inclusão')

      run = run_with_audience({ 'custom_attribute' => { 'key' => 'cidade', 'mode' => 'exclude',
                                                        'operator' => 'contains', 'value' => 'paulo' } })
      expect(run.data['audience_filtered']).to be(true)
      expect(sent).to be_empty
    end

    it 'does not filter a manual call' do
      run = run_with_audience({ 'exclude_phones' => ['5511999990000'] }, 'disparo' => 'manual')

      expect(sent.map { |params| params[:content] }).to eq(['oi'])
      expect(run.data['audience_filtered']).to be_nil
    end
  end

  describe 'janela de horário (schedule) e filtro de atendente' do
    before do
      add_step('start', 1)
      add_step('send_text', 2, 'text' => 'oi')
      flow.update!(trigger_config: { 'schedule' => { 'enabled' => true, 'start' => '08:00', 'end' => '18:00',
                                                     'days' => [1, 2, 3, 4, 5] } })
    end

    it 'runs inside the window on a listed day' do
      stub_now(Time.utc(2026, 12, 14, 15, 0)) # segunda 12:00 em São Paulo

      run = run_flow

      expect(sent.map { |params| params[:content] }).to eq(['oi'])
      expect(run.data['schedule_filtered']).to be_nil
    end

    it 'does not run outside the window and records it in Execuções' do
      stub_now(Time.utc(2026, 12, 15, 2, 0)) # segunda 23:00 em São Paulo

      run = run_flow

      expect(sent).to be_empty
      expect(run.status).to eq('completed')
      expect(run.data['schedule_filtered']).to be(true)
      expect(run.data['log'].map { |entry| entry['entry'] }.join)
        .to include('Não rodou: fora da janela de horário (seg, ter, qua, qui, sex 08:00–18:00).')
    end

    it 'does not run on an unlisted day, and a manual call runs anyway' do
      stub_now(Time.utc(2026, 12, 13, 15, 0)) # domingo 12:00 em São Paulo

      run = run_flow
      expect(run.data['schedule_filtered']).to be(true)

      run = run_flow('disparo' => 'manual')
      expect(sent.map { |params| params[:content] }).to eq(['oi'])
      expect(run.data['schedule_filtered']).to be_nil
    end

    it 'supports a window crossing midnight' do
      flow.update!(trigger_config: { 'schedule' => { 'enabled' => true, 'start' => '22:00', 'end' => '06:00',
                                                     'days' => [5] } })
      stub_now(Time.utc(2026, 12, 12, 8, 0)) # sábado 05:00, madrugada da sexta listada

      run = run_flow

      expect(sent.map { |params| params[:content] }).to eq(['oi'])
      expect(run.data['schedule_filtered']).to be_nil
    end

    it 'unassigned only runs without an agent; specific only for that agent' do
      agent = create(:user, account: account, role: 'agent')
      other = create(:user, account: account, role: 'agent')
      flow.update!(trigger_config: { 'audience' => { 'assignee_mode' => 'unassigned' } })

      run = run_flow
      expect(sent.map { |params| params[:content] }).to eq(['oi'])
      expect(run.data['audience_filtered']).to be_nil

      conversation.update!(assignee: agent)
      sent.clear
      run = run_flow
      expect(sent).to be_empty
      expect(run.data['log'].map { |entry| entry['entry'] }.join).to include('conversa já tem atendente')

      flow.update!(trigger_config: { 'audience' => { 'assignee_mode' => 'specific', 'assignee_id' => other.id } })
      run = run_flow
      expect(run.data['log'].map { |entry| entry['entry'] }.join).to include('atendente fora do filtro')

      flow.update!(trigger_config: { 'audience' => { 'assignee_mode' => 'specific', 'assignee_id' => agent.id } })
      run = run_flow
      expect(sent.map { |params| params[:content] }).to eq(['oi'])
      expect(run.data['audience_filtered']).to be_nil
    end
  end

  describe 'gatilhos de edição (contact_updated/deal_updated)' do
    it 'contact edited fires to the most recent open conversation' do
      flow.update!(trigger_type: 'contact_updated')
      add_step('start', 1)
      add_step('send_text', 2, 'text' => 'dados atualizados')

      ConversationFlows::TriggerService.contact_updated(conversation.contact, { 'name' => %w[Antes Depois] })

      expect(sent.map { |params| params[:content] }).to eq(['dados atualizados'])
    end

    it 'contact label-only change does not fire contact_updated' do
      flow.update!(trigger_type: 'contact_updated')
      add_step('start', 1)
      add_step('send_text', 2, 'text' => 'não chega')

      ConversationFlows::TriggerService.contact_updated(conversation.contact, { 'updated_at' => [1, 2] })

      expect(sent).to be_empty
      expect(flow.runs).to be_empty
    end

    it 'contact edited without an open conversation records and does not send' do
      flow.update!(trigger_type: 'contact_updated')
      add_step('start', 1)
      add_step('send_text', 2, 'text' => 'não chega')
      conversation.update!(status: :resolved)

      ConversationFlows::TriggerService.contact_updated(conversation.contact, { 'email' => %w[a@x.com b@x.com] })

      expect(sent).to be_empty
      run = flow.runs.order(:created_at).last
      expect(run.status).to eq('completed')
      expect(run.data['log'].map { |entry| entry['entry'] }.join)
        .to include('Não rodou: contato editado sem conversa aberta.')
    end

    it 'deal edited fires with the deal; stage-only change does not duplicate deal_moved_to_stage' do
      pipeline = Pipeline.create!(account: account, name: 'Vendas')
      stage = pipeline.stages.create!(account: account, name: 'Novo', position: 1)
      deal = Deal.create!(account: account, pipeline: pipeline, stage: stage, contact: conversation.contact,
                          conversation: conversation, name: 'Negócio')
      flow.update!(trigger_type: 'deal_updated')
      add_step('start', 1)
      add_step('send_text', 2, 'text' => 'negócio atualizado')

      ConversationFlows::TriggerService.deal_updated(deal, { 'stage_id' => [1, 2] })
      expect(sent).to be_empty

      ConversationFlows::TriggerService.deal_updated(deal, { 'amount_in_cents' => [100, 200] })
      expect(sent.map { |params| params[:content] }).to eq(['negócio atualizado'])
      expect(flow.runs.order(:created_at).last.deal_id).to eq(deal.id)
    end

    it 'registers the new trigger types' do
      expect(ConversationFlow::TRIGGER_TYPES).to include('contact_updated', 'deal_updated')
    end
  end
end

RSpec.describe ConversationFlow do
  it 'entry keyword matches without accent or case' do
    flow = described_class.new(account: create(:account), name: 'T', trigger_type: 'message_received',
                               trigger_config: { 'keywords' => ['orçamento'] })
    message = instance_double(Message, content: 'Quero um ORCAMENTO', incoming?: true)

    expect(flow.trigger_matches?(message: message)).to be(true)
  end

  it 'human_pause_minutes blocks the bot after a recent human reply only when configured' do
    account = create(:account)
    conversation = create(:conversation, account: account)
    agent = create(:user, account: account, role: 'agent')
    create(:message, account: account, inbox: conversation.inbox, conversation: conversation,
                     message_type: :outgoing, sender: agent, content: 'Oi, sou a atendente')
    message = instance_double(Message, content: 'orçamento', incoming?: true)

    paused = described_class.new(account: account, name: 'P', trigger_type: 'message_received',
                                 trigger_config: { 'keywords' => ['orçamento'], 'human_pause_minutes' => 60 })
    expect(paused.trigger_matches?(message: message, conversation: conversation)).to be(false)

    unpaused = described_class.new(account: account, name: 'U', trigger_type: 'message_received',
                                   trigger_config: { 'keywords' => ['orçamento'] })
    expect(unpaused.trigger_matches?(message: message, conversation: conversation)).to be(true)
  end

  describe 'message_kind e media_types do gatilho' do
    let(:account) { create(:account) }
    let(:conversation) { create(:conversation, account: account) }

    def flow_with(config)
      described_class.new(account: account, name: "K#{SecureRandom.hex(3)}", trigger_type: 'message_received',
                          trigger_config: config)
    end

    def incoming_message(content)
      create(:message, account: account, inbox: conversation.inbox, conversation: conversation,
                       message_type: :incoming, content: content)
    end

    it 'any (default) keeps the old keyword behavior for text and media' do
      text = incoming_message('quero orçamento')
      media = incoming_message('legenda orçamento')
      media.attachments.create!(account: account, file_type: :image)

      expect(flow_with({ 'keywords' => ['orçamento'] }).trigger_matches?(message: text)).to be(true)
      expect(flow_with({ 'keywords' => ['orçamento'] }).trigger_matches?(message: media)).to be(true)
    end

    it 'text requires content without attachments; media with caption is not text' do
      text = incoming_message('oi')
      media = incoming_message('legenda')
      media.attachments.create!(account: account, file_type: :image)
      empty = incoming_message('')

      expect(flow_with({ 'message_kind' => 'text' }).trigger_matches?(message: text)).to be(true)
      expect(flow_with({ 'message_kind' => 'text' }).trigger_matches?(message: media)).to be(false)
      expect(flow_with({ 'message_kind' => 'text' }).trigger_matches?(message: empty)).to be(false)
    end

    it 'media checks the attachment type; empty media_types means all' do
      image = incoming_message('foto')
      image.attachments.create!(account: account, file_type: :image)
      audio = incoming_message('')
      audio.attachments.create!(account: account, file_type: :audio)
      text = incoming_message('oi')

      expect(flow_with({ 'message_kind' => 'media' }).trigger_matches?(message: image)).to be(true)
      expect(flow_with({ 'message_kind' => 'media', 'media_types' => ['audio'] }).trigger_matches?(message: audio)).to be(true)
      expect(flow_with({ 'message_kind' => 'media', 'media_types' => ['audio'] }).trigger_matches?(message: image)).to be(false)
      expect(flow_with({ 'message_kind' => 'media' }).trigger_matches?(message: text)).to be(false)
    end

    it 'keyword still checks the caption when configured with media' do
      media = incoming_message('segue o comprovante')
      media.attachments.create!(account: account, file_type: :file)
      config = { 'message_kind' => 'media', 'media_types' => ['file'], 'keywords' => ['comprovante'] }

      expect(flow_with(config).trigger_matches?(message: media)).to be(true)
      config['keywords'] = ['boleto']
      expect(flow_with(config).trigger_matches?(message: media)).to be(false)
    end
  end
end
