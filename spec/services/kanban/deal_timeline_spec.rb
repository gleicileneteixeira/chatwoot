require 'rails_helper'

# Linha do tempo única do negócio: nunca mistura negócio A com B, mesmo
# sendo do mesmo cliente; mensagem só da conversa vinculada ao negócio.
describe Kanban::DealTimeline do
  let!(:account) { create(:account) }
  let!(:user) { create(:user, account: account) }
  let!(:contact) { create(:contact, account: account) }
  let!(:pipeline) { Pipeline.create!(account: account, name: 'Vendas') }
  let!(:stage) { Stage.create!(account: account, pipeline: pipeline, name: 'Negociação') }
  let!(:conversation) { create(:conversation, account: account, contact: contact) }
  let!(:other_conversation) { create(:conversation, account: account, contact: contact) }
  let!(:deal) do
    Deal.create!(account: account, pipeline: pipeline, stage: stage, contact: contact,
                 conversation: conversation, name: 'Negócio A')
  end
  let!(:other_deal) do
    Deal.create!(account: account, pipeline: pipeline, stage: stage, contact: contact,
                 conversation: other_conversation, name: 'Negócio B')
  end

  it 'junta nota, tarefa, mensagem, etapa e criação só deste negócio' do
    DealNote.create!(account: account, deal: deal, user: user, body: 'Nota do A')
    DealNote.create!(account: account, deal: other_deal, user: user, body: 'Nota do B')
    Event.create!(account: account, contact: contact, deal: deal, kind: 'activity',
                  title: 'Ligar para o A', scheduled_at: 1.day.from_now, done_at: Time.current)
    create(:message, account: account, conversation: conversation, content: 'Mensagem do A')
    create(:message, account: account, conversation: other_conversation, content: 'Mensagem do B')
    deal.update!(stage: Stage.create!(account: account, pipeline: pipeline, name: 'Pago'))

    entries = described_class.new(deal: deal).perform[:entries]
    bodies = entries.map { |entry| entry[:body] }.compact
    types = entries.map { |entry| entry[:type] }

    expect(bodies).to include('Nota do A', 'Mensagem do A')
    expect(bodies).not_to include('Nota do B', 'Mensagem do B')
    expect(types).to include('note', 'task_created', 'task_completed', 'message',
                             'deal_stage_change', 'deal_created')
  end

  it 'pagina com cursor sem repetir a primeira página' do
    3.times { |i| DealNote.create!(account: account, deal: deal, user: user, body: "Nota #{i}") }

    first = described_class.new(deal: deal, limit: 2).perform
    second = described_class.new(deal: deal, limit: 2, before: first[:next_before]).perform

    expect(first[:has_more]).to be(true)
    expect(second[:entries].map { |e| e[:id] }).not_to intersect(first[:entries].map { |e| e[:id] })
  end
end
