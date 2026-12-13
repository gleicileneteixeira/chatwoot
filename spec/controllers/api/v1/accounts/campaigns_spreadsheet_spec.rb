require 'rails_helper'

RSpec.describe 'Campaigns spreadsheet API', type: :request do
  let(:account) { create(:account) }
  let(:administrator) { create(:user, account: account, role: :administrator) }
  let!(:channel) do
    create(:channel_whatsapp, account: account, provider: 'unoapi', sync_templates: false, validate_provider_config: false)
  end
  let(:inbox) { channel.inbox }

  it 'previews a CSV upload with counts and per-line errors' do
    file = Tempfile.new(['leads', '.csv'])
    file.write("nome;telefone;valor\nMaria;11987654321;10\nRuim;123;20\n")
    file.rewind
    post "/api/v1/accounts/#{account.id}/campaigns/import_preview",
         params: { file: Rack::Test::UploadedFile.new(file.path, 'text/csv') },
         headers: administrator.create_new_auth_token
    expect(response).to have_http_status(:success)
    body = JSON.parse(response.body, symbolize_names: true)
    expect(body[:valid_count]).to eq(1)
    expect(body[:error_count]).to eq(1)
    expect(body[:variables]).to eq(['valor'])
  end

  it 'creates lead logs from a spreadsheet audience and exposes them' do
    post "/api/v1/accounts/#{account.id}/campaigns",
         params: { campaign: {
           title: 'Planilha', message: 'Oi #name, valor #valor', inbox_id: inbox.id,
           scheduled_at: 1.hour.from_now.iso8601,
           send_window: { enabled: true, days: [1, 2, 3, 4, 5], start_time: '09:00', end_time: '18:00',
                          timezone: 'America/Sao_Paulo' },
           audience: [
             { name: 'Maria', phone_number: '+5511987654321', source: 'spreadsheet', variables: { valor: '10' } },
             { name: 'Ruim', phone_number: '123', source: 'spreadsheet' }
           ]
         } },
         headers: administrator.create_new_auth_token, as: :json
    expect(response).to have_http_status(:success)
    campaign = account.campaigns.last
    expect(campaign.campaign_logs.count).to eq(2)
    expect(campaign.campaign_logs.pending.first.variables).to eq({ 'valor' => '10' })
    expect(campaign.campaign_logs.skipped.first.reason).to eq('invalid_phone')

    get "/api/v1/accounts/#{account.id}/campaigns/#{campaign.display_id}/logs",
        headers: administrator.create_new_auth_token, as: :json
    body = JSON.parse(response.body, symbolize_names: true)
    expect(body[:counts]).to eq({ pending: 1, skipped: 1 })
    expect(body[:logs].size).to eq(2)

    post "/api/v1/accounts/#{account.id}/campaigns/#{campaign.display_id}/pause",
         headers: administrator.create_new_auth_token, as: :json
    expect(campaign.reload.paused?).to be true

    post "/api/v1/accounts/#{account.id}/campaigns/#{campaign.display_id}/cancel",
         headers: administrator.create_new_auth_token, as: :json
    expect(campaign.reload.cancelled?).to be true
    expect(campaign.campaign_logs.pending.count).to eq(0)
  end
end
