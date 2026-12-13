require 'rails_helper'

describe DealContact do
  let!(:account) { create(:account) }
  let!(:creator) { create(:user, account: account) }
  let!(:pipeline) { Pipeline.create!(account: account, name: 'Vendas') }
  let!(:stage) { Stage.create!(account: account, pipeline: pipeline, name: 'Negociação') }
  let!(:contact) { create(:contact, account: account) }
  let!(:additional) { create(:contact, account: account) }
  let!(:deal) do
    Deal.create!(account: account, pipeline: pipeline, stage: stage, contact: contact,
                 name: 'Negócio', creator: creator)
  end

  it 'sem adicionais, só o contato principal aparece' do
    expect(deal.additional_contacts).to be_empty
    expect(deal.all_contacts).to eq([contact])
    expect(deal.webhook_data[:deal][:additional_contacts]).to eq([])
  end

  it 'contato adicional aparece junto e entra no webhook, sem trocar o principal' do
    deal.additional_contacts << additional

    expect(deal.all_contacts).to eq([contact, additional])
    expect(deal.contact).to eq(contact)
    expect(deal.webhook_data[:deal][:additional_contacts].map { |item| item[:id] }).to eq([additional.id])
    expect(deal.webhook_data[:contact][:id]).to eq(contact.id)
  end

  it 'não duplica o contato principal como adicional' do
    expect(deal.deal_contacts.new(contact: contact)).not_to be_valid
  end

  it 'recusa contato de outra conta' do
    outsider = create(:contact)

    expect(deal.deal_contacts.new(contact: outsider)).not_to be_valid
  end

  it 'quem vira principal sai dos adicionais' do
    deal.additional_contacts << additional

    deal.update!(contact: additional)

    expect(deal.additional_contacts).to be_empty
    expect(deal.all_contacts).to eq([additional])
  end
end
