require 'rails_helper'

# Gatilhos novos: varredura por tempo (sem resposta, data chegando,
# agendamento próximo) e eventos (contato novo, primeira mensagem,
# tarefa concluída), sempre com dedupe por evento.
RSpec.describe ConversationFlows::TriggerSweepService do
  let(:account) { create(:account) }
  let(:conversation) { create(:conversation, account: account) }
  let(:sent) { [] }
  # 12:00 em São Paulo (fuso padrão quando a conta não tem um).
  let(:now) { Time.utc(2026, 12, 15, 15, 0) }

  before do
    builder = instance_double(Messages::MessageBuilder)
    allow(builder).to receive(:perform) { true }
    allow(Messages::MessageBuilder).to receive(:new) do |_sender, _conversation, params|
      sent << params
      builder
    end
  end

  def create_flow(trigger, config = {}, text = 'oi')
    flow = ConversationFlow.create!(account: account, name: "Fluxo #{SecureRandom.hex(4)}",
                                    trigger_type: trigger, trigger_config: config)
    flow.steps.create!(block_type: 'start', position: 1, config: {})
    flow.steps.create!(block_type: 'send_text', position: 2, config: { 'text' => text })
    flow
  end

  def sweep(at = now)
    allow(Time).to receive(:current).and_return(at)
    described_class.new(now: at).perform
  end

  def incoming(at, content = 'preciso de ajuda', target_conversation = conversation)
    create(:message, account: account, inbox: target_conversation.inbox, conversation: target_conversation,
                     message_type: :incoming, sender: target_conversation.contact, content: content, created_at: at)
  end

  def create_deal(target_conversation = conversation)
    pipeline = Pipeline.create!(account: account, name: "Vendas #{SecureRandom.hex(3)}")
    stage = pipeline.stages.create!(account: account, name: 'Novo', position: 1)
    Deal.create!(account: account, pipeline: pipeline, stage: stage, contact: target_conversation.contact,
                 conversation: target_conversation, name: 'Negócio')
  end

  it 'registers the new trigger types' do
    expect(ConversationFlow::TRIGGER_TYPES).to include(
      'customer_no_reply', 'date_approaching', 'appointment_upcoming',
      'contact_created', 'first_message', 'task_completed'
    )
  end

  describe 'customer_no_reply' do
    before { create_flow('customer_no_reply', { 'no_reply_minutes' => 30 }, 'ainda aí? {{sem_resposta_minutos}} min') }

    it 'fires once when the last real message is incoming for at least X minutes' do
      incoming(now - 40.minutes)
      conversation.update!(waiting_since: now - 40.minutes)

      sweep
      sweep(now + 5.minutes)

      expect(sent.map { |params| params[:content] }).to eq(['ainda aí? 40 min'])
    end

    it 'does not fire when the customer wrote again recently' do
      incoming(now - 40.minutes)
      incoming(now - 5.minutes, 'alguém aí?')
      conversation.update!(waiting_since: now - 40.minutes)

      sweep

      expect(sent).to be_empty
    end

    it 'does not fire when an agent already replied after the customer' do
      incoming(now - 40.minutes)
      agent = create(:user, account: account, role: 'agent')
      create(:message, account: account, inbox: conversation.inbox, conversation: conversation,
                       message_type: :outgoing, sender: agent, content: 'já te respondo', created_at: now - 5.minutes)
      conversation.update!(waiting_since: nil)

      sweep

      expect(sent).to be_empty
    end

    it 'does not fire without no_reply_minutes configured' do
      ConversationFlow.where(trigger_type: 'customer_no_reply').update_all(trigger_config: {}) # rubocop:disable Rails/SkipsModelValidations
      incoming(now - 40.minutes)
      conversation.update!(waiting_since: now - 40.minutes)

      sweep

      expect(sent).to be_empty
    end

    it 'schedule-filtered sweep records nothing and retries when the window opens' do
      flow = ConversationFlow.find_by(trigger_type: 'customer_no_reply')
      flow.update!(trigger_config: { 'no_reply_minutes' => 30,
                                     'schedule' => { 'enabled' => true, 'start' => '13:00', 'end' => '18:00' } })
      incoming(now - 40.minutes)
      conversation.update!(waiting_since: now - 40.minutes)

      sweep(now) # 12:00 em São Paulo, fora da janela
      expect(sent).to be_empty
      expect(flow.runs).to be_empty

      sweep(now + 2.hours) # 14:00 em São Paulo, dentro da janela
      expect(sent.map { |params| params[:content] }).to eq(['ainda aí? 160 min'])
    end

    it 'assignee audience filter blocks until the conversation is assigned to that agent' do
      agent = create(:user, account: account, role: 'agent')
      flow = ConversationFlow.find_by(trigger_type: 'customer_no_reply')
      flow.update!(trigger_config: { 'no_reply_minutes' => 30,
                                     'audience' => { 'assignee_mode' => 'specific', 'assignee_id' => agent.id } })
      incoming(now - 40.minutes)
      conversation.update!(waiting_since: now - 40.minutes)

      sweep
      expect(sent).to be_empty
      expect(flow.runs).to be_empty

      conversation.update!(assignee: agent)
      sweep(now + 5.minutes)
      expect(sent.size).to eq(1)
    end
  end

  describe 'date_approaching' do
    it 'fires days_before a DD/MM date, with variables, once per occurrence' do
      flow = create_flow('date_approaching', { 'date_field' => 'aniversario', 'days_before' => 1 },
                         'amanhã é {{data.quando}}')
      conversation.contact.update!(custom_attributes: { 'aniversario' => '16/12' })

      sweep
      sweep(now + 5.minutes)

      expect(sent.map { |params| params[:content] }).to eq(['amanhã é 16/12/2026'])
      expect(flow.runs.count).to eq(1)
    end

    it 'full date is one-off unless recurring is set' do
      create_flow('date_approaching', { 'date_field' => 'vencimento', 'days_before' => 0 }, 'vence hoje')
      conversation.contact.update!(custom_attributes: { 'vencimento' => '2025-12-15' })

      sweep

      expect(sent).to be_empty
    end

    it 'recurring full birth date fires every year' do
      create_flow('date_approaching', { 'date_field' => 'aniversario', 'days_before' => 0, 'recurring' => true },
                  'parabéns!')
      conversation.contact.update!(custom_attributes: { 'aniversario' => '15/12/1990' })

      sweep

      expect(sent.map { |params| params[:content] }).to eq(['parabéns!'])
    end

    it 'without an open conversation records once and does not send' do
      flow = create_flow('date_approaching', { 'date_field' => 'aniversario', 'days_before' => 0 }, 'parabéns!')
      contact = create(:contact, account: account, custom_attributes: { 'aniversario' => '15/12' })
      expect(contact.conversations).to be_empty

      sweep
      sweep(now + 5.minutes)

      expect(sent).to be_empty
      expect(flow.runs.count).to eq(1)
      expect(flow.runs.last.data['log'].map { |entry| entry['entry'] }.join).to include('sem conversa aberta')
    end
  end

  describe 'appointment_upcoming' do
    it 'fires minutes_before with appointment variables, once per event' do
      flow = create_flow('appointment_upcoming', { 'minutes_before' => 60 },
                         'Lembrete: {{agendamento.titulo}} {{agendamento.quando}} em {{agendamento.minutos}} min')
      deal = create_deal
      Event.create!(account: account, contact: conversation.contact, deal: deal, kind: 'activity',
                    title: 'Retorno', scheduled_at: now + 30.minutes, schedule_type: 'reminder')

      sweep
      sweep(now + 5.minutes)

      expect(sent.map { |params| params[:content] }).to eq(['Lembrete: Retorno 15/12/2026 12:30 em 30 min'])
      expect(flow.runs.last.deal_id).to eq(deal.id)
    end

    it 'does not fire for past, far away, done or won-deal appointments' do
      create_flow('appointment_upcoming', { 'minutes_before' => 60 }, 'lembrete')
      deal = create_deal
      base = { account: account, contact: conversation.contact, deal: deal, kind: 'activity', schedule_type: 'reminder' }
      Event.create!(base.merge(title: 'Passado', scheduled_at: now - 10.minutes))
      Event.create!(base.merge(title: 'Longe', scheduled_at: now + 3.hours))
      Event.create!(base.merge(title: 'Feito', scheduled_at: now + 30.minutes, done_at: now))
      won_deal = create_deal
      won_deal.update!(status: :won)
      Event.create!(base.merge(title: 'Ganho', deal: won_deal, scheduled_at: now + 30.minutes))

      sweep

      expect(sent).to be_empty
    end
  end

  describe 'contact_created' do
    it 'fires to the most recent open conversation, once per contact' do
      create_flow('contact_created', {}, 'bem-vindo!')
      contact = conversation.contact

      ConversationFlows::TriggerService.contact_created(contact)
      ConversationFlows::TriggerService.contact_created(contact)

      expect(sent.map { |params| params[:content] }).to eq(['bem-vindo!'])
    end

    it 'without an open conversation records once and does not send' do
      flow = create_flow('contact_created', {}, 'bem-vindo!')
      contact = create(:contact, account: account)

      ConversationFlows::TriggerService.contact_created(contact)
      ConversationFlows::TriggerService.contact_created(contact)

      expect(sent).to be_empty
      expect(flow.runs.count).to eq(1)
      expect(flow.runs.last.data['log'].map { |entry| entry['entry'] }.join)
        .to include('contato novo sem conversa aberta')
    end
  end

  describe 'first_message' do
    it 'fires only on the first incoming message of the conversation' do
      create_flow('first_message', {}, 'primeira vez aqui!')
      first = incoming(now)
      second = incoming(now + 1.minute, 'segunda')

      ConversationFlows::TriggerService.message_created(first)
      ConversationFlows::TriggerService.message_created(first)
      ConversationFlows::TriggerService.message_created(second)

      expect(sent.map { |params| params[:content] }).to eq(['primeira vez aqui!'])
    end

    it 'automation outgoing before does not count as the first message' do
      flow = create_flow('first_message', {}, 'primeira vez aqui!')
      create(:message, account: account, inbox: conversation.inbox, conversation: conversation,
                       message_type: :outgoing, content: 'mensagem do robô',
                       content_attributes: { 'conversation_flow_id' => flow.id }, created_at: now - 1.minute)
      first = incoming(now)

      ConversationFlows::TriggerService.message_created(first)

      expect(sent.map { |params| params[:content] }).to eq(['primeira vez aqui!'])
    end
  end

  describe 'task_completed' do
    it 'fires with deal and task variables, once per task' do
      flow = create_flow('task_completed', {}, 'tarefa {{tarefa.titulo}} concluída')
      deal = create_deal
      task = Event.create!(account: account, contact: conversation.contact, deal: deal, kind: 'activity',
                           title: 'Ligar', scheduled_at: now, done_at: now)

      ConversationFlows::TriggerService.task_completed(task)
      ConversationFlows::TriggerService.task_completed(task)

      expect(sent.map { |params| params[:content] }).to eq(['tarefa Ligar concluída'])
      expect(flow.runs.last.deal_id).to eq(deal.id)
    end

    it 'does not fire for a task that is not done' do
      create_flow('task_completed', {}, 'concluída')
      deal = create_deal
      task = Event.create!(account: account, contact: conversation.contact, deal: deal, kind: 'activity',
                           title: 'Ligar', scheduled_at: now)

      ConversationFlows::TriggerService.task_completed(task)

      expect(sent).to be_empty
    end
  end
end

RSpec.describe ConversationFlows::TriggerSweepJob do
  it 'runs the sweep service' do
    expect(ConversationFlows::TriggerSweepService).to receive(:perform)
    described_class.perform_now
  end
end
