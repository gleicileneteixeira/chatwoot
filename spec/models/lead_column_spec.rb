require 'rails_helper'

describe LeadColumn do
  let!(:account) { create(:account) }

  it 'marca a conversa sem mudar o status dela' do
    column = account.lead_columns.create!(name: 'Aguardando retorno')
    conversation = create(:conversation, account: account, status: 'open')

    conversation.update!(lead_column: column)

    expect(conversation.reload.status).to eq('open')
    expect(conversation.lead_column).to eq(column)
  end

  it 'excluir a coluna devolve o card para a coluna do status' do
    column = account.lead_columns.create!(name: 'Follow-up')
    conversation = create(:conversation, account: account, status: 'pending', lead_column: column)

    column.destroy!

    expect(conversation.reload.lead_column_id).to be_nil
    expect(conversation.status).to eq('pending')
  end

  it 'não duplica nome na mesma conta e valida a cor' do
    account.lead_columns.create!(name: 'Follow-up')

    expect(account.lead_columns.new(name: 'follow-up')).not_to be_valid
    expect(account.lead_columns.new(name: 'Outra', color: 'roxo')).not_to be_valid
  end

  it 'ordem do quadro mistura personalizada entre as fixas' do
    column = account.lead_columns.create!(name: 'Aguardando retorno')
    account.update!(leads_board_order: ['open', column.board_key, 'pending', 'resolved', 'custom:999'])

    expect(described_class.board_order(account)).to eq(['open', column.board_key, 'pending', 'resolved'])
  end

  it 'sem ordem salva, fixas primeiro e personalizadas depois' do
    column = account.lead_columns.create!(name: 'Follow-up')

    expect(described_class.board_order(account)).to eq(%w[open pending resolved] + [column.board_key])
  end
end
