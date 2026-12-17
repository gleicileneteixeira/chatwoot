# Talks to the robot bridge login endpoints so the TikTok login QR code and
# the verification puzzle can be shown inside Chatwoot, without opening the
# bridge status page. Never raises: any failure returns nil/false and is
# logged, so a bridge outage never breaks the inbox settings page.
class TiktokLite::BridgeLoginService
  include TiktokLite::BridgeConfig

  LOGIN_PATH = '/login'
  QR_PATH = '/login/qr'
  CODE_PATH = '/login/code'
  EMAIL_PATH = '/login/email'
  TAP_PATH = '/login/tap'
  SCREENSHOT_PATH = '/login/screenshot'
  TIMEOUT_SECONDS = 5
  # Clicar na opção Email leva mais que uma leitura de estado: a ponte
  # consulta o TikSocket e clica; 5s estourava e a tela dizia que não
  # clicou mesmo com o clique a caminho.
  EMAIL_TIMEOUT_SECONDS = 20
  # A foto do quebra-cabeça sai de um navegador de verdade na ponte e
  # pode demorar bem mais que uma leitura de estado: com 5s o pedido
  # estourava, a tela ficava sem imagem e sem erro para ela arrastar.
  SCREENSHOT_TIMEOUT_SECONDS = 35

  # Detalhe da última falha (configuração faltando, HTTP da ponte ou
  # exceção), para a tela mostrar o motivo real e o próximo passo.
  attr_reader :last_error

  def initialize(inbox)
    @inbox = inbox
    @channel = inbox.channel
  end

  def login_state
    @last_error = bridge_missing_reason
    return nil if @last_error

    response = get(LOGIN_PATH)
    unless response.is_a?(Net::HTTPSuccess)
      @last_error = "bridge_http_#{response&.code}"
      Rails.logger.warn("[TiktokLite] Bridge login state for inbox #{@inbox.id} answered #{response&.code}")
      return nil
    end

    JSON.parse(response.body)
  rescue StandardError => e
    @last_error = "#{e.class}: #{e.message}"
    log_failure('login state', e)
    nil
  end

  # Toca na opção "Email" da verificação do TikTok pela ponte
  # (POST /login/email), que clica pelo botão detectado — sem o toque
  # por coordenada que errava quando a janela mudava de lugar.
  def request_email_code
    response = post(EMAIL_PATH, {}, timeout: EMAIL_TIMEOUT_SECONDS)
    return { ok: true } if response.is_a?(Net::HTTPSuccess)

    { ok: false, error: bridge_error_message(response) }
  rescue StandardError => e
    log_failure('email code request', e)
    { ok: false, error: e.message }
  end

  def request_qr
    response = post(QR_PATH, {})
    response.is_a?(Net::HTTPSuccess)
  rescue StandardError => e
    log_failure('QR request', e)
    false
  end

  # Devolve { ok: true } ou { ok: false, error: "mensagem da ponte" } para
  # o painel mostrar por que o código não foi aceito, em vez de só
  # sumir sem dizer nada.
  def submit_code(code)
    response = post(CODE_PATH, { code: code.to_s })
    return { ok: true } if response.is_a?(Net::HTTPSuccess)

    { ok: false, error: bridge_error_message(response) }
  rescue StandardError => e
    log_failure('code submit', e)
    { ok: false, error: e.message }
  end

  def submit_tap(x:, y:, x2:, y2:)
    response = post(TAP_PATH, { x: x, y: y, x2: x2, y2: y2 })
    response.is_a?(Net::HTTPSuccess)
  rescue StandardError => e
    log_failure('tap submit', e)
    false
  end

  def puzzle_screenshot
    response = get(SCREENSHOT_PATH, timeout: SCREENSHOT_TIMEOUT_SECONDS)
    return nil unless response.is_a?(Net::HTTPSuccess)

    [response.body, response['Content-Type'] || 'image/jpeg']
  rescue StandardError => e
    log_failure('puzzle screenshot', e)
    nil
  end

  private

  def http_for(uri, timeout: TIMEOUT_SECONDS)
    http = Net::HTTP.new(uri.host, uri.port)
    http.use_ssl = uri.scheme == 'https'
    http.open_timeout = TIMEOUT_SECONDS
    http.read_timeout = timeout
    http
  end

  def headers
    { 'Authorization' => "Bearer #{bridge_token}" }
  end

  def get(path, timeout: TIMEOUT_SECONDS)
    return nil if bridge_url.blank? || bridge_token.blank?

    uri = URI.parse("#{bridge_url}#{path}")
    http_for(uri, timeout: timeout).request(Net::HTTP::Get.new(uri.request_uri, headers))
  end

  def post(path, body, timeout: TIMEOUT_SECONDS)
    return nil if bridge_url.blank? || bridge_token.blank?

    uri = URI.parse("#{bridge_url}#{path}")
    request = Net::HTTP::Post.new(
      uri.request_uri,
      headers.merge('Content-Type' => 'application/json')
    )
    request.body = body.to_json
    http_for(uri, timeout: timeout).request(request)
  end

  def bridge_error_message(response)
    return 'ponte do TikTok sem resposta' if response.nil?

    body = JSON.parse(response.body.to_s) rescue {}
    error = body['error'].presence || body['message'].presence
    return error if error

    "ponte respondeu #{response.code}"
  end

  def log_failure(action, error)
    Rails.logger.warn("[TiktokLite] Bridge #{action} failed for inbox #{@inbox.id}: #{error.class}: #{error.message}")
  end
end
