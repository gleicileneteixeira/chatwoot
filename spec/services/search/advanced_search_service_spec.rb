require 'rails_helper'

describe Search::AdvancedSearchService do
  let!(:account) { create(:account) }
  let!(:agent) { create(:user, account: account, role: :agent) }
  let!(:other_agent) { create(:user, account: account, role: :agent) }
  let!(:pipeline) { Pipeline.create!(account: account, name: 'Vendas') }
  let!(:stage) { Stage.create!(account: account, pipeline: pipeline, name: 'Negociação') }
  let!(:other_stage) { Stage.create!(account: account, pipeline: pipeline, name: 'Fechamento') }
  let!(:contact) do
    create(:contact, account: account, name: 'Maria Silva', email: 'maria@example.com', phone_number: '+5511987654321')
  end
  let!(:deal) do
    Deal.create!(account: account, pipeline: pipeline, stage: stage, contact: contact,
                 name: 'Financiamento Maria', creator: other_agent, assignee: other_agent)
  end
  let!(:task) do
    Event.create!(account: account, deal: deal, contact: contact, kind: 'activity',
                  title: 'Ligar para Maria', scheduled_at: 1.day.from_now)
  end

  def search(params, user: agent, search_account: account)
    described_class.new(current_user: user, current_account: search_account, params: params).perform
  end

  before { account.disable_features!(:hide_contacts_for_agent, :hide_all_chats_for_agent) }

  it 'acha contato, negócio e tarefa pelo mesmo termo' do
    result = search({ q: 'Maria' })

    expect(result[:contacts]).to include(contact)
    expect(result[:deals]).to include(deal)
    expect(result[:tasks]).to include(task)
  end

  it 'acha com ou sem acento e sem importar maiúscula' do
    accented_contact = create(:contact, account: account, name: 'José Conceição', email: 'jose@example.com')
    plain_contact = create(:contact, account: account, name: 'Jose Sem Acento', email: 'jose2@example.com')
    accented_deal = Deal.create!(account: account, pipeline: pipeline, stage: stage, contact: accented_contact,
                                 name: 'Financiamento José')
    accented_task = Event.create!(account: account, deal: accented_deal, contact: accented_contact, kind: 'activity',
                                  title: 'Ligar para José', scheduled_at: 1.day.from_now)

    result = search({ q: 'jose' })
    expect(result[:contacts]).to include(accented_contact, plain_contact)
    expect(result[:deals]).to include(accented_deal)
    expect(result[:tasks]).to include(accented_task)
    expect(search({ q: 'JOSÉ', type: 'contacts' })[:contacts]).to include(accented_contact, plain_contact)
    expect(search({ q: 'conceicao', type: 'contacts' })[:contacts]).to include(accented_contact)
  end

  it 'busca só o tipo pedido' do
    expect(search({ q: 'Maria', type: 'deals' }).keys).to eq([:deals])
  end

  it 'filtra contato por telefone sem máscara e por email' do
    expect(search({ q: '11987654321', type: 'contacts', contact_field: 'phone' })[:contacts]).to include(contact)
    expect(search({ q: 'maria@example', type: 'contacts', contact_field: 'email' })[:contacts]).to include(contact)
    expect(search({ q: 'Maria', type: 'contacts', contact_field: 'email' })[:contacts]).not_to include(contact)
  end

  it 'filtra negócio por funil, etapa, status e responsável' do
    expect(search({ type: 'deals', pipeline_id: pipeline.id, stage_id: stage.id })[:deals]).to include(deal)
    expect(search({ type: 'deals', stage_id: other_stage.id })[:deals]).not_to include(deal)
    expect(search({ type: 'deals', deal_status: 'won' })[:deals]).not_to include(deal)
    expect(search({ type: 'deals', assignee_id: other_agent.id })[:deals]).to include(deal)
    expect(search({ type: 'deals', assignee_id: 'mine' })[:deals]).not_to include(deal)
    expect(search({ type: 'deals', assignee_id: 'none' })[:deals]).not_to include(deal)
  end

  it 'responsável também acha negócio em que a pessoa só participa' do
    deal.participants << agent

    expect(search({ type: 'deals', assignee_id: 'mine' })[:deals]).to include(deal)
  end

  it 'filtra tarefa por situação e vencimento' do
    overdue = Event.create!(account: account, deal: deal, contact: contact, kind: 'activity',
                            title: 'Cobrar documento', scheduled_at: 1.day.ago)
    done = Event.create!(account: account, deal: deal, contact: contact, kind: 'activity',
                         title: 'Enviar proposta', scheduled_at: 2.days.ago, done_at: Time.current)

    expect(search({ type: 'tasks', task_status: 'pending' })[:tasks]).to include(task)
    expect(search({ type: 'tasks', task_status: 'pending' })[:tasks]).not_to include(overdue, done)
    expect(search({ type: 'tasks', task_status: 'overdue' })[:tasks]).to include(overdue)
    expect(search({ type: 'tasks', task_status: 'done' })[:tasks]).to include(done)
    expect(search({ type: 'tasks', due_from: Date.current.iso8601, due_to: 2.days.from_now.to_date.iso8601 })[:tasks]).to include(task)
    expect(search({ type: 'tasks', due_to: Date.current.iso8601 })[:tasks]).not_to include(task)
  end

  it 'não vaza registro de outra conta' do
    other_account = create(:account)
    other_pipeline = Pipeline.create!(account: other_account, name: 'Vendas')
    other_account_stage = Stage.create!(account: other_account, pipeline: other_pipeline, name: 'Novo')
    other_contact = create(:contact, account: other_account, name: 'Maria Outra', email: 'outra@example.com')
    other_deal = Deal.create!(account: other_account, pipeline: other_pipeline, stage: other_account_stage,
                              contact: other_contact, name: 'Financiamento Maria')
    other_task = Event.create!(account: other_account, deal: other_deal, contact: other_contact, kind: 'activity',
                               title: 'Ligar para Maria', scheduled_at: 1.day.from_now)

    result = search({ q: 'Maria' })

    expect(result[:contacts]).not_to include(other_contact)
    expect(result[:deals]).not_to include(other_deal)
    expect(result[:tasks]).not_to include(other_task)
  end

  it 'com conversas escondidas, negócio e tarefa só para quem responde' do
    account.enable_features!(:hide_all_chats_for_agent)

    expect(search({ q: 'Maria', type: 'deals' })[:deals]).not_to include(deal)
    expect(search({ q: 'Maria', type: 'tasks' })[:tasks]).not_to include(task)
    expect(search({ q: 'Maria', type: 'deals' }, user: other_agent)[:deals]).to include(deal)

    deal.participants << agent
    expect(search({ q: 'Maria', type: 'deals' })[:deals]).to include(deal)
    expect(search({ q: 'Maria', type: 'tasks' })[:tasks]).to include(task)
  end

  it 'administrador vê negócio mesmo com conversas escondidas' do
    admin = create(:user, account: account, role: :administrator)
    account.enable_features!(:hide_all_chats_for_agent)

    expect(search({ q: 'Maria', type: 'deals' }, user: admin)[:deals]).to include(deal)
  end

  it 'contato escondido para atendente continua escondido' do
    account.enable_features!(:hide_contacts_for_agent)

    expect(search({ q: 'Maria', type: 'contacts' })[:contacts]).not_to include(contact)
  end

  it 'pagina com limite máximo' do
    result = search({ type: 'deals', page: 1, per_page: 500 })

    expect(result[:deals].limit_value).to eq(25)
    expect(result[:deals].total_count).to eq(1)
  end

  it 'sem termo, lista recentes para navegar pelas abas' do
    result = search({})

    expect(result[:contacts]).to include(contact)
    expect(result[:deals]).to include(deal)
    expect(result[:tasks]).to include(task)
  end
end
