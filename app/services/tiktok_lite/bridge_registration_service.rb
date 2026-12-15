# Registers a TikTok Lite inbox on the robot bridge so the user does not have
# to copy identifier/secret into the bridge stack by hand.
# Never raises: any failure returns :failed and is logged, so inbox creation
# is never blocked by the bridge being down.
class TiktokLite::BridgeRegistrationService
  include TiktokLite::BridgeConfig

  REGISTRATION_PATH = '/register-inbox'
  TIMEOUT_SECONDS = 5

  # Detalhe do último resultado, para a tela mostrar o motivo real
  # (ex.: ponte respondeu 401 = token diferente do da stack da ponte)
  # em vez de só "não foi possível falar com a ponte".
  attr_reader :last_error

  def initialize(inbox)
    @inbox = inbox
    @channel = inbox.channel
  end

  def call
    @last_error = bridge_missing_reason
    return :skipped if @last_error

    response = post_registration
    return :registered if response.is_a?(Net::HTTPSuccess)

    @last_error = "bridge_http_#{response.code}"
    Rails.logger.warn("[TiktokLite] Bridge registration for inbox #{@inbox.id} answered #{response.code}")
    :failed
  rescue StandardError => e
    @last_error = "#{e.class}: #{e.message}"
    Rails.logger.warn("[TiktokLite] Bridge registration failed for inbox #{@inbox.id}: #{@last_error}")
    :failed
  end

  private

  def post_registration
    uri = URI.parse("#{bridge_url}#{REGISTRATION_PATH}")
    http = Net::HTTP.new(uri.host, uri.port)
    http.use_ssl = uri.scheme == 'https'
    http.open_timeout = TIMEOUT_SECONDS
    http.read_timeout = TIMEOUT_SECONDS
    request = Net::HTTP::Post.new(
      uri.request_uri,
      'Content-Type' => 'application/json',
      'Authorization' => "Bearer #{bridge_token}"
    )
    request.body = {
      identifier: @channel.identifier,
      secret: @channel.secret,
      webhook_url: @channel.webhook_url,
      inbox_name: @inbox.name
    }.to_json
    http.request(request)
  end
end
