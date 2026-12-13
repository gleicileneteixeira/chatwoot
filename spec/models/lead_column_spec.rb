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

  it 'posição do card é estável: atividade não reordena, arrastar grava e mudar de coluna vai para o fim' do
    first = create(:conversation, account: account, status: 'open')
    second = create(:conversation, account: account, status: 'open')
    # Conversa nova entra no topo.
    expect(second.lead_position).to be < first.lead_position

    # Responder/receber mensagem mexe na atividade, não na posição.
    position = second.lead_position
    second.update!(last_activity_at: Time.current)
    expect(second.reload.lead_position).to eq(position)

    # Arrastar dentro da coluna grava a posição manual.
    second.update!(lead_position: first.lead_position + 512)
    expect(second.reload.lead_position).to eq(first.lead_position + 512)

    # Mudar de coluna: fim da fila da coluna nova.
    pending_card = create(:conversation, account: account, status: 'pending')
    second.update!(status: 'pending')
    expect(second.reload.lead_position).to be > pending_card.lead_position

    # Marcar numa personalizada também é fim da fila dela; mudar o
    # status com a marca continua na mesma coluna e não reordena.
    column = account.lead_columns.create!(name: 'Follow-up')
    marked = create(:conversation, account: account, status: 'open', lead_column: column)
    second.update!(lead_column: column)
    expect(second.reload.lead_position).to be > marked.lead_position
    position = second.lead_position
    second.update!(status: 'resolved')
    expect(second.reload.lead_position).to eq(position)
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

    expect(described_class.board_order(account)).to eq(['open', column.board_key, 'pending', 'snoozed', 'resolved'])
  end

  it 'sem ordem salva, fixas primeiro e personalizadas depois' do
    column = account.lead_columns.create!(name: 'Follow-up')

    expect(described_class.board_order(account)).to eq(%w[open pending snoozed resolved] + [column.board_key])
  end

  it 'ocultar coluna fixa não muda status nem tira o card da personalizada' do
    column = account.lead_columns.create!(name: 'Aguardando retorno')
    pending = create(:conversation, account: account, status: 'pending')
    marked = create(:conversation, account: account, status: 'pending', lead_column: column)
    account.update!(leads_hidden_columns: ['pending'])

    expect(described_class.hidden_fixed_keys(account)).to eq(['pending'])
    expect(pending.reload.status).to eq('pending')
    expect(marked.reload.lead_column).to eq(column)
    # A ordem do quadro continua com a oculta, para reexibir no lugar.
    expect(described_class.board_order(account)).to include('pending')
  end

  it 'ocultas só aceitam chaves fixas conhecidas, sem duplicar' do
    account.update!(leads_hidden_columns: ['pending', 'pending', 'custom:1', 'inventada'])

    expect(described_class.hidden_fixed_keys(account)).to eq(['pending'])
  end

  it 'coluna fixa Adiado entra na ordem salva antiga e pode ser ocultada' do
    account.update!(leads_board_order: %w[resolved open pending], leads_hidden_columns: ['snoozed'])

    expect(described_class.board_order(account)).to eq(%w[resolved open pending snoozed])
    expect(described_class.hidden_fixed_keys(account)).to eq(['snoozed'])
  end
  it 'cor da coluna fixa nasce colorida e só aceita pastel conhecido' do
    expect(described_class.fixed_column_colors(account)).to eq(
      'open' => 'violet', 'pending' => 'amber', 'snoozed' => 'blue', 'resolved' => 'green'
    )

    account.update!(leads_fixed_column_colors: { 'pending' => 'pink', 'open' => 'preto', 'custom:1' => 'rose' })

    colors = described_class.fixed_column_colors(account)
    expect(colors['pending']).to eq('pink')
    expect(colors['open']).to eq('violet')
    expect(colors).not_to have_key('custom:1')
  end
end
