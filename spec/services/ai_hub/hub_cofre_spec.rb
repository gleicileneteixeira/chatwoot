require 'rails_helper'

RSpec.describe 'Hub de IA cofre (pacote 44)' do
  # Sem as ACTIVE_RECORD_ENCRYPTION_* no ambiente de teste a validação
  # barra qualquer credencial; aqui testamos provedor/nome, não a cifra.
  before { allow(Chatwoot).to receive(:encryption_configured?).and_return(true) }

  it 'aceita provedores novos e várias chaves do mesmo provedor' do
    expect(AiHub::Credential::PROVIDERS.keys).to include(
      'groq', 'openrouter', 'gemini', 'cerebras', 'mistral', 'ollama', 'elevenlabs', 'openai_compatible'
    )
    account = create(:account)
    10.times do |i|
      cred = account.ai_hub_credentials.new(provider: 'groq', label: "Groq conta #{i + 1}", api_key: "key-#{i}")
      expect(cred).to be_valid
    end
  end

  it 'ollama local não exige chave e elevenlabs é voz fora da rota de texto' do
    account = create(:account)
    expect(account.ai_hub_credentials.new(provider: 'ollama', label: 'Local')).to be_valid
    expect(AiHub::Credential::VOICE_PROVIDERS).to eq(%w[elevenlabs])
  end

  it 'bolinha somente gratuitas nasce ligada' do
    expect(create(:account).ai_hub_free_only?).to be(true)
  end
end
