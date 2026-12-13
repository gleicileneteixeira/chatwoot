require 'rails_helper'

describe Campaign do
  let(:account) { create(:account) }
  let(:window) do
    { 'enabled' => true, 'days' => [1, 2, 3, 4, 5], 'start_time' => '09:00', 'end_time' => '18:00',
      'timezone' => 'America/Sao_Paulo' }
  end
  let(:campaign) { create(:campaign, account: account, send_window: window) }

  describe 'send window' do
    it 'allows weekday business hours in the window timezone' do
      monday_10am_sp = Time.zone.parse('2026-12-14 13:00 UTC') # 10:00 in Sao Paulo
      expect(campaign.within_send_window?(monday_10am_sp)).to be true
    end

    it 'blocks nights and weekends and finds the next opening' do
      saturday = Time.zone.parse('2026-12-12 15:00 UTC')
      expect(campaign.within_send_window?(saturday)).to be false
      next_time = campaign.next_send_window_time(saturday)
      expect(next_time.in_time_zone('America/Sao_Paulo').strftime('%a %H:%M')).to eq('Mon 09:00')
    end

    it 'rejects an inverted window' do
      invalid = build(:campaign, account: account, send_window: window.merge('end_time' => '08:00'))
      expect(invalid).not_to be_valid
    end

    it 'is disabled without a window, keeping legacy campaigns untouched' do
      legacy = create(:campaign, account: account)
      expect(legacy.send_window_enabled?).to be false
      expect(legacy.within_send_window?).to be true
      expect(legacy.lead_tracking?).to be false
    end
  end

  describe 'pause/resume/cancel' do
    it 'pauses and resumes an active campaign' do
      expect(campaign.pause!).to be true
      expect(campaign.reload.paused?).to be true
      expect(campaign.resume!).to be true
      expect(campaign.reload.active?).to be true
    end

    it 'cancels and marks pending leads as skipped with reason' do
      campaign.campaign_logs.create!(name: 'Maria', phone_number: '+5511987654321', status: 'pending')
      expect(campaign.cancel!).to be true
      log = campaign.campaign_logs.first
      expect(log.status).to eq('skipped')
      expect(log.reason).to eq('cancelled')
      expect(campaign.cancel!).to be false
    end

    it 'completes only when no pending lead remains' do
      campaign.processing!
      campaign.campaign_logs.create!(phone_number: '+5511987654321', status: 'pending')
      campaign.complete_if_all_leads_done!
      expect(campaign.reload.processing?).to be true
      campaign.campaign_logs.update_all(status: 'sent') # rubocop:disable Rails/SkipsModelValidations
      campaign.complete_if_all_leads_done!
      expect(campaign.reload.completed?).to be true
    end
  end
end
