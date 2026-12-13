# Cliente mínimo das APIs Google Calendar v3 e People v1.
# Renova o access_token com o refresh_token quando expira.
class Google::ApiClient
  class Error < StandardError; end

  CALENDAR_BASE = 'https://www.googleapis.com/calendar/v3'.freeze
  PEOPLE_BASE = 'https://people.googleapis.com/v1'.freeze

  def initialize(connection)
    @connection = connection
  end

  def get(url, params = {})
    request(:get, url, params: params)
  end

  def post(url, body)
    request(:post, url, body: body)
  end

  def patch(url, body)
    request(:patch, url, body: body)
  end

  def delete(url)
    request(:delete, url)
  end

  private

  def request(method, url, params: nil, body: nil)
    refresh_token! if @connection.token_expired?
    response = connection.public_send(method, url) do |req|
      req.headers['Authorization'] = "Bearer #{@connection.access_token}"
      req.headers['Content-Type'] = 'application/json'
      req.params.update(params) if params.present?
      req.body = body.to_json if body.present?
    end
    return {} if response.status == 204
    raise Error, "Google API #{response.status}: #{response.body.to_s.truncate(300)}" unless response.success?

    JSON.parse(response.body.presence || '{}')
  end

  def connection
    @connection_http ||= Faraday.new { |f| f.adapter Faraday.default_adapter }
  end

  def refresh_token!
    raise Error, 'Conexão Google sem refresh_token; conecte de novo.' if @connection.refresh_token.blank?

    response = Faraday.post('https://oauth2.googleapis.com/token') do |req|
      req.headers['Content-Type'] = 'application/x-www-form-urlencoded'
      req.body = URI.encode_www_form(
        client_id: GlobalConfigService.load('GOOGLE_OAUTH_CLIENT_ID', nil),
        client_secret: GlobalConfigService.load('GOOGLE_OAUTH_CLIENT_SECRET', nil),
        refresh_token: @connection.refresh_token,
        grant_type: 'refresh_token'
      )
    end
    raise Error, "Renovação Google #{response.status}" unless response.success?

    data = JSON.parse(response.body)
    @connection.update!(
      access_token: data['access_token'],
      expires_at: Time.current + data['expires_in'].to_i.seconds
    )
  end
end
