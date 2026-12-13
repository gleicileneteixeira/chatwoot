require 'rails_helper'

describe DealParticipant do
  let!(:account) { create(:account) }
  let!(:creator) { create(:user, account: account) }
  let!(:participant) { create(:user, account: account) }
  let!(:pipeline) { Pipeline.create!(account: account, name: 'Vendas') }
  let!(:stage) { Stage.create!(account: account, pipeline: pipeline, name: 'Negociação') }
  let!(:contact) { create(:contact, account: account) }
  let!(:deal) do
    Deal.create!(account: account, pipeline: pipeline, stage: stage, contact: contact,
                 name: 'Negócio', creator: creator)
  end

  it 'sem participantes, só o criador responde e enxerga na visão só meus' do
    expect(deal.participants).to be_empty
    expect(deal.responsible_users).to eq([creator])
    expect(Deal.visible_to_user(creator)).to include(deal)
    expect(Deal.visible_to_user(participant)).not_to include(deal)
  end

  it 'participante adicional responde junto e enxerga na visão só meus' do
    deal.participants << participant

    expect(deal.responsible_users).to contain_exactly(creator, participant)
    expect(Deal.visible_to_user(participant)).to include(deal)
  end

  it 'não duplica o responsável principal como participante' do
    deal.update!(assignee: participant)

    expect(deal.deal_participants.new(user: participant)).not_to be_valid
  end

  it 'recusa participante de outra conta' do
    outsider = create(:user)

    expect(deal.deal_participants.new(user: outsider)).not_to be_valid
  end
end
