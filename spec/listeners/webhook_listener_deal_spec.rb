require 'rails_helper'

# Webhooks de negócio (Integrações → Webhook): deal_created, deal_updated,
# deal_stage_changed, deal_won, deal_lost e tarefas do negócio.
describe WebhookListener do
  let(:listener) { described_class.instance }
  let!(:account) { create(:account) }
  let!(:contact) { create(:contact, account: account) }
  let!(:pipeline) { Pipeline.create!(account: account, name: 'Vendas') }
  let!(:stage) { Stage.create!(account: account, pipeline: pipeline, name: 'Negociação') }
  let!(:next_stage) { Stage.create!(account: account, pipeline: pipeline, name: 'Pago') }
  let!(:deal) do
    Deal.create!(account: account, pipeline: pipeline, stage: stage, contact: contact,
                 name: 'Negócio teste', amount_in_cents: 150_000)
  end

  def deal_event(name, data = {})
    Events::Base.new(name, Time.zone.now, { deal: deal }.merge(data))
  end

  before do
    create(:webhook, account: account,
                     subscriptions: %w[deal_created deal_updated deal_stage_changed deal_won deal_lost
                                       deal_task_created deal_task_completed])
  end

  it 'aceita os eventos de negócio nas assinaturas do webhook' do
    webhook = account.webhooks.first
    expect(webhook).to be_valid
    expect(Webhook::ALLOWED_WEBHOOK_EVENTS).to include('deal_created', 'deal_stage_changed', 'deal_won')
  end

  it 'entrega deal_created com payload de negócio, contato e conta' do
    expect(WebhookJob).to receive(:perform_later) do |_url, payload, type, **_kwargs|
      expect(type).to eq(:account_webhook)
      expect(payload[:event]).to eq('deal_created')
      expect(payload[:account][:id]).to eq(account.id)
      expect(payload[:deal][:id]).to eq(deal.id)
      expect(payload[:deal][:amount]).to eq(1500.0)
      expect(payload[:deal][:stage]).to eq({ id: stage.id, name: 'Negociação' })
      expect(payload[:contact][:id]).to eq(contact.id)
      expect(payload[:conversation]).to be_nil
    end
    listener.deal_created(deal_event(:'deal.created'))
  end

  it 'entrega deal_stage_changed com etapa anterior e alterações' do
    expect(WebhookJob).to receive(:perform_later) do |_url, payload, _type, **_kwargs|
      expect(payload[:event]).to eq('deal_stage_changed')
      expect(payload[:previous_stage]).to eq({ id: stage.id, name: 'Negociação' })
      expect(payload[:changed_attributes]).to include(
        { 'stage_id' => { previous_value: stage.id, current_value: next_stage.id } }
      )
    end
    listener.deal_stage_changed(
      deal_event(:'deal.stage_changed',
                 changed_attributes: { 'stage_id' => [stage.id, next_stage.id] },
                 previous_stage: { id: stage.id, name: stage.name })
    )
  end

  it 'entrega deal_won e deal_task_completed' do
    task = Event.create!(account: account, contact: contact, deal: deal, kind: 'activity',
                         title: 'Ligar', scheduled_at: 1.day.from_now, done_at: Time.current)
    expect(WebhookJob).to receive(:perform_later).twice
    listener.deal_won(deal_event(:'deal.won'))
    listener.deal_task_completed(deal_event(:'deal.task_completed', task: task))
  end

  it 'não entrega para webhook sem a assinatura do evento' do
    account.webhooks.first.update!(subscriptions: ['deal_created'])
    expect(WebhookJob).not_to receive(:perform_later)
    listener.deal_won(deal_event(:'deal.won'))
  end

  describe 'disparo pelo modelo' do
    it 'dispara deal_created, deal_updated, deal_stage_changed e deal_won' do
      dispatched = []
      allow(Rails.configuration.dispatcher).to receive(:dispatch) do |event_name, _ts, _data|
        dispatched << event_name
      end
      new_deal = Deal.create!(account: account, pipeline: pipeline, stage: stage, contact: contact, name: 'Novo')
      new_deal.update!(stage: next_stage)
      new_deal.mark_as_won!
      expect(dispatched).to include('deal.created', 'deal.updated', 'deal.stage_changed', 'deal.won')
    end

    it 'não dispara em reordenação (só position) nem sob suppress_webhooks' do
      dispatched = []
      allow(Rails.configuration.dispatcher).to receive(:dispatch) do |event_name, _ts, _data|
        dispatched << event_name
      end
      deal.update!(position: 99)
      Deal.suppress_webhooks do
        Deal.create!(account: account, pipeline: pipeline, stage: stage, contact: contact, name: 'Importado')
      end
      expect(dispatched.grep(/deal\./)).to be_empty
    end

    it 'dispara tarefa criada e concluída só para activity do negócio' do
      dispatched = []
      allow(Rails.configuration.dispatcher).to receive(:dispatch) do |event_name, _ts, _data|
        dispatched << event_name
      end
      task = Event.create!(account: account, contact: contact, deal: deal, kind: 'activity',
                           title: 'Ligar', scheduled_at: 1.day.from_now)
      task.update!(done: true)
      Event.create!(account: account, contact: contact, deal: deal, kind: 'note', title: 'Nota')
      expect(dispatched).to include('deal.task_created', 'deal.task_completed')
      expect(dispatched.count('deal.task_created')).to eq(1)
    end
  end
end
