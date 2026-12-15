require 'rails_helper'

RSpec.describe 'TiktokLite bridge services' do
  let(:channel) do
    instance_double(
      Channel::TiktokLite,
      additional_attributes: additional_attributes,
      identifier: 'identifier',
      secret: 'secret',
      webhook_url: 'https://example.com/webhook'
    )
  end
  let(:inbox) { instance_double(Inbox, id: 32, name: 'tiktok', channel: channel) }
  let(:additional_attributes) { { 'bridge_url' => 'https://ponte.example.com' } }

  around do |example|
    original = ENV.fetch('TIKTOK_BRIDGE_STATUS_TOKEN', nil)
    ENV.delete('TIKTOK_BRIDGE_STATUS_TOKEN')
    example.run
    original ? ENV['TIKTOK_BRIDGE_STATUS_TOKEN'] = original : ENV.delete('TIKTOK_BRIDGE_STATUS_TOKEN')
  end

  it 'skips registration with a clear reason when the token is missing everywhere' do
    service = TiktokLite::BridgeRegistrationService.new(inbox)
    expect(service.call).to eq(:skipped)
    expect(service.last_error).to eq('missing_bridge_token')
  end

  it 'uses TIKTOK_BRIDGE_STATUS_TOKEN from the stack when the inbox has no token' do
    ENV['TIKTOK_BRIDGE_STATUS_TOKEN'] = 'token-da-stack'
    service = TiktokLite::BridgeLoginService.new(inbox)
    expect(service.bridge_configured?).to be(true)
    expect(service.bridge_missing_reason).to be_nil
  end

  it 'reports the missing token on login state instead of a silent failure' do
    service = TiktokLite::BridgeLoginService.new(inbox)
    expect(service.login_state).to be_nil
    expect(service.last_error).to eq('missing_bridge_token')
  end
end
