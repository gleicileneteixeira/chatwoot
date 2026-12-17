# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Channel::Api do
  # This validation happens in ApplicationRecord
  describe 'length validations' do
    let(:channel_api) { create(:channel_api) }

    context 'when it validates webhook_url length' do
      it 'valid when within limit' do
        channel_api.webhook_url = 'a' * Limits::URL_LENGTH_LIMIT
        expect(channel_api.valid?).to be true
      end

      it 'invalid when crossed the limit' do
        channel_api.webhook_url = 'a' * (Limits::URL_LENGTH_LIMIT + 1)
        channel_api.valid?
        expect(channel_api.errors[:webhook_url]).to include("is too long (maximum is #{Limits::URL_LENGTH_LIMIT} characters)")
      end
    end
  end

  describe '#inbox for Lite subclasses' do
    it 'resolves a TiktokLite inbox when the channel is found as Channel::Api' do
      account = create(:account)
      channel = Channel::TiktokLite.create!(account: account)
      inbox = create(:inbox, account: account, channel: channel)

      found = described_class.find_by!(identifier: channel.identifier)

      expect(found.inbox).to eq(inbox)
    end
  end
end
