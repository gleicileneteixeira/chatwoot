require 'rails_helper'

# Pacote 45: delay de segurança da macro (3s só no disparo de
# mensagem, fila por caixa/número), Esperar manual somando ao
# mínimo, idempotência e ação Iniciar fluxo.
RSpec.describe 'Macro delay de segurança + Esperar + Iniciar fluxo (pacote 45)' do
  let(:account) { create(:account) }
  let(:inbox) { create(:inbox, account: account) }
  let(:conversation) { create(:conversation, account: account, inbox: inbox) }
  let(:user) { create(:user, account: account) }

  before { create(:inbox_member, user: user, inbox: inbox) }

  def build_macro(actions, name: "Macro #{SecureRandom.hex(4)}")
    create(:macro, account: account, name: name, actions: actions)
  end

  def public_messages(conv = conversation)
    conv.messages.where(private: false).order(:created_at).pluck(:content)
  end

  it 'validates wait_delay range and start_flow presence on save' do
    expect(build_macro([{ 'action_name' => 'wait_delay', 'action_params' => [30] }])).to be_persisted
    expect(Macro.new(account: account, name: 'x', actions: [{ 'action_name' => 'wait_delay', 'action_params' => [0] }])).not_to be_valid
    expect(Macro.new(account: account, name: 'x', actions: [{ 'action_name' => 'wait_delay', 'action_params' => [3601] }])).not_to be_valid
    expect(Macro.new(account: account, name: 'x', actions: [{ 'action_name' => 'start_flow', 'action_params' => [] }])).not_to be_valid
    expect(Macro.new(account: account, name: 'x', actions: [{ 'action_name' => 'start_flow', 'action_params' => [7] }])).to be_valid
  end

  it 'sends the first message now and schedules the second at least 3s later; internal actions do not wait' do
    macro = build_macro([
                          { 'action_name' => 'send_message', 'action_params' => ['um'] },
                          { 'action_name' => 'add_label', 'action_params' => ['vip'] },
                          { 'action_name' => 'send_message', 'action_params' => ['dois'] }
                        ])

    expect do
      Macros::ExecutionService.new(macro, conversation, user).perform
    end.to have_enqueued_job(MacrosExecutionStepJob)

    expect(public_messages).to eq(['um'])
    expect(conversation.reload.label_list).to include('vip')
    job = ActiveJob::Base.queue_adapter.enqueued_jobs.find { |j| j[:job] == MacrosExecutionStepJob }
    expect(job[:at]).to be >= 3.seconds.from_now.to_f - 1
  end

  it 'spaces sends across conversations of the same inbox (fila por número)' do
    other = create(:conversation, account: account, inbox: inbox)
    create(:inbox_member, user: user, inbox: inbox)
    macro = build_macro([{ 'action_name' => 'send_message', 'action_params' => ['oi'] }])

    Macros::ExecutionService.new(macro, conversation, user).perform
    expect(public_messages).to eq(['oi'])

    expect do
      Macros::ExecutionService.new(macro, other, user).perform
    end.to have_enqueued_job(MacrosExecutionStepJob)
    expect(public_messages(other)).to be_empty
  end

  it 'manual Esperar adds on top of the 3s minimum instead of replacing it' do
    macro = build_macro([
                          { 'action_name' => 'send_message', 'action_params' => ['um'] },
                          { 'action_name' => 'wait_delay', 'action_params' => [10] },
                          { 'action_name' => 'send_message', 'action_params' => ['dois'] }
                        ])

    Macros::ExecutionService.new(macro, conversation, user).perform
    expect(public_messages).to eq(['um'])
    first_job = ActiveJob::Base.queue_adapter.enqueued_jobs.find { |j| j[:job] == MacrosExecutionStepJob }
    expect(first_job[:at]).to be >= 10.seconds.from_now.to_f - 1

    # Continuação depois do Esperar: ainda deve os 3s do mínimo.
    ActiveJob::Base.queue_adapter.enqueued_jobs.clear
    MacrosExecutionStepJob.new.perform(
      macro, conversation, user,
      execution_id: SecureRandom.uuid,
      index: 2, safety_debt: 3, sent_before: true
    )
    expect(public_messages).to eq(['um'])
    expect(ActiveJob::Base.queue_adapter.enqueued_jobs.any? { |j| j[:job] == MacrosExecutionStepJob }).to be(true)
  end

  it 'does not duplicate when clicked again while running, and warns in the conversation' do
    macro = build_macro([
                          { 'action_name' => 'send_message', 'action_params' => ['um'] },
                          { 'action_name' => 'wait_delay', 'action_params' => [60] },
                          { 'action_name' => 'send_message', 'action_params' => ['dois'] }
                        ])

    Macros::ExecutionService.new(macro, conversation, user).perform
    result = Macros::ExecutionService.new(macro, conversation, user).perform

    expect(result).to eq(:already_running)
    expect(public_messages).to eq(['um'])
    expect(conversation.messages.where(private: true).pluck(:content).join).to include('já está rodando')
  end

  it 'start_flow uses the manual-call checks and records macro + agent in the note' do
    flow = ConversationFlow.create!(account: account, name: 'Qualificar', trigger_type: 'manual')
    flow.steps.create!(block_type: 'start', position: 1, config: {})
    macro = build_macro([{ 'action_name' => 'start_flow', 'action_params' => [flow.id] }], name: 'Qualifica')

    Macros::ExecutionService.new(macro, conversation, user).perform

    expect(flow.runs.count).to eq(1)
    note = conversation.messages.where(private: true).pluck(:content).join
    expect(note).to include('Fluxo de automação chamado: Qualificar')
    expect(note).to include('pela macro "Qualifica"')
  end

  it 'start_flow to an inactive or other-inbox flow fails visibly and sends nothing' do
    other_inbox = create(:inbox, account: account)
    flow = ConversationFlow.create!(account: account, name: 'Outra caixa', trigger_type: 'manual', inbox: other_inbox)
    flow.steps.create!(block_type: 'start', position: 1, config: {})
    macro = build_macro([{ 'action_name' => 'start_flow', 'action_params' => [flow.id] }])

    Macros::ExecutionService.new(macro, conversation, user).perform

    expect(flow.runs.count).to eq(0)
    expect(conversation.messages.where(private: true).pluck(:content).join).to include('outra caixa de entrada')
  end
end
