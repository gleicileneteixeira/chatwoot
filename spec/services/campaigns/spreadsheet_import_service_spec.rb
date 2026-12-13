require 'rails_helper'

describe Campaigns::SpreadsheetImportService do
  let(:account) { create(:account) }

  it 'parses nome/telefone plus variable columns and normalizes BR phones' do
    csv = "nome;telefone;valor\nMaria;(11) 98765-4321;R$ 100\nJoão;+55 21 97654-3210;R$ 200\n"
    result = described_class.new(account: account, content: csv).perform

    expect(result[:error]).to be_nil
    expect(result[:valid_count]).to eq(2)
    expect(result[:variables]).to eq(['valor'])
    expect(result[:rows].first[:phone_number]).to eq('+5511987654321')
    expect(result[:rows].first[:variables]).to eq({ 'valor' => 'R$ 100' })
  end

  it 'reports invalid and duplicate lines and counts existing contacts' do
    create(:contact, account: account, phone_number: '+5511987654321')
    csv = "nome,telefone\nMaria,11987654321\nMaria de novo,11987654321\nSem fone,123\n"
    result = described_class.new(account: account, content: csv).perform

    expect(result[:valid_count]).to eq(1)
    expect(result[:duplicate_count]).to eq(1)
    expect(result[:error_count]).to eq(1)
    expect(result[:existing_count]).to eq(1)
    expect(result[:new_count]).to eq(0)
    expect(result[:rows][1][:errors]).to eq(['duplicate_phone'])
    expect(result[:rows][2][:line]).to eq(4)
  end

  it 'rejects a spreadsheet without a phone column' do
    result = described_class.new(account: account, content: "nome,email\nMaria,m@test.com\n").perform
    expect(result[:error]).to eq('missing_phone_column')
  end
end

describe Campaigns::LeadLogBuilder do
  let(:account) { create(:account) }
  let(:campaign) { create(:campaign, account: account) }

  it 'creates pending/skipped logs and links existing contacts without duplicating' do
    contact = create(:contact, account: account, phone_number: '+5511987654321')
    entries = [
      { 'name' => 'Maria', 'phone_number' => '11987654321', 'variables' => { 'valor' => '10' } },
      { 'name' => 'Maria 2', 'phone_number' => '+5511987654321' },
      { 'name' => 'Ruim', 'phone_number' => '123' },
      { 'name' => 'Novo', 'phone_number' => '21976543210' }
    ]
    pending = described_class.new(campaign: campaign).perform(entries)

    expect(pending.keys).to contain_exactly('+5511987654321', '+5521976543210')
    expect(campaign.campaign_logs.pending.count).to eq(2)
    expect(campaign.campaign_logs.skipped.pluck(:reason)).to contain_exactly('duplicate_phone', 'invalid_phone')
    expect(campaign.campaign_logs.find_by(phone_number: '+5511987654321', status: 'pending').contact).to eq(contact)
    expect(account.contacts.count).to eq(1)
  end
end
