# Conexão Google (Agenda + Contatos) de um usuário numa conta.
# Login é OAuth uma vez; senha nunca é guardada. Tokens ficam
# criptografados (mesmas chaves ACTIVE_RECORD_ENCRYPTION_* do Hub de IA).
class GoogleConnection < ApplicationRecord
  belongs_to :account
  belongs_to :user
  has_many :google_sync_links, dependent: :destroy
  has_many :google_calendar_events, dependent: :destroy

  encrypts :access_token if Chatwoot.encryption_configured?
  encrypts :refresh_token if Chatwoot.encryption_configured?

  validates :google_email, presence: true
  validates :user_id, uniqueness: { scope: :account_id }

  def self.configured?
    GlobalConfigService.load('GOOGLE_OAUTH_CLIENT_ID', nil).present? &&
      GlobalConfigService.load('GOOGLE_OAUTH_CLIENT_SECRET', nil).present?
  end

  def token_expired?
    expires_at.blank? || expires_at <= 1.minute.from_now
  end
end
