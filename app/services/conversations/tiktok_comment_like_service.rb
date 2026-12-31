# frozen_string_literal: true

require 'net/http'
require 'openssl'
require 'uri'
require 'json'

# Curtir o comentário original do TikTok pela ponte, uma única vez.
#
# Contrato seguro com a ponte (documentado no README-PACOTE-41):
#   POST {origem do webhook_url da caixa}/tiktok/comments/like
#   Headers: Content-Type application/json, Idempotency-Key,
#            X-ATTO-Timestamp, X-ATTO-Signature: sha256=HMAC(secret, "ts.body")
#   Body: {event, conversation_id, inbox_id, comment_id, video_id, username}
#   Ponte responde 200 {status:"liked"|"already_liked"} só depois de curtir
#   (ou de já ter curtido com a mesma Idempotency-Key). Erro: 4xx/5xx
#   {error:"motivo em português"}.
#
# Idempotência: estado guardado na conversa; já curtido não chama a ponte
# de novo. Timeout/incerto guarda "pending" com a MESMA chave, e tentar de
# novo reusa a chave — a ponte deduplica e nunca curte duas vezes.
module Conversations
  class TiktokCommentLikeService
    Result = Struct.new(:ok, :state, :error, keyword_init: true)
    TIMEOUT_SECONDS = 10

    def initialize(conversation:, user: nil, http: nil)
      @conversation = conversation
      @user = user
      @http = http
    end

    def perform
      origin = TiktokOrigin.from(@conversation)
      return failure('Curtir só existe em conversa de comentário do TikTok.') unless origin.comment?
      if origin.comment_id.blank?
        return failure('Este comentário não tem identificador do TikTok, então não é seguro curtir.')
      end
      return Result.new(ok: true, state: 'liked') if liked?

      channel = @conversation.inbox&.channel
      endpoint = bridge_endpoint(channel)
      return failure('A ponte do TikTok não está configurada nesta caixa.') if endpoint.blank?

      key = idempotency_key(origin)
      mark_state('pending', key)
      response = post_signed(endpoint, channel, payload(origin), key)
      handle_response(response, key)
    rescue Net::OpenTimeout, Net::ReadTimeout, Timeout::Error
      # Incerto: pode ter curtido. Mantém pending + mesma chave; tentar de
      # novo não duplica porque a ponte deduplica pela chave.
      failure('A ponte demorou para confirmar a curtida. Toque em tentar de novo — não vai curtir duas vezes.', state: 'pending')
    rescue StandardError => e
      Rails.logger.warn("[TiktokCommentLike] conversation_id=#{@conversation.id} erro=#{e.class}")
      failure('Não consegui curtir o comentário agora. Tente de novo em instantes.', state: 'pending')
    end

    private

    def attrs
      (@conversation.additional_attributes || {}).deep_stringify_keys
    end

    def liked?
      attrs['tiktok_comment_like_state'] == 'liked' || attrs['tiktok_comment_liked_at'].present?
    end

    def idempotency_key(origin)
      attrs['tiktok_comment_like_key'].presence ||
        "atto-like-#{@conversation.account_id}-#{@conversation.id}-#{origin.comment_id}"
    end

    def mark_state(state, key)
      merged = attrs.merge('tiktok_comment_like_state' => state, 'tiktok_comment_like_key' => key)
      merged['tiktok_comment_liked_at'] = Time.current.iso8601 if state == 'liked'
      merged['tiktok_comment_liked_by'] = @user&.id if state == 'liked' && @user
      @conversation.update!(additional_attributes: merged)
    end

    def bridge_endpoint(channel)
      webhook = channel&.webhook_url.to_s.strip
      return nil if webhook.blank?

      uri = URI.parse(webhook)
      return nil unless %w[http https].include?(uri.scheme) && uri.host.present?

      # Só a origem configurada pela administradora na caixa; caminho fixo.
      "#{uri.scheme}://#{uri.host}#{uri.port && uri.port != uri.default_port ? ":#{uri.port}" : ''}/tiktok/comments/like"
    rescue URI::InvalidURIError
      nil
    end

    def payload(origin)
      {
        event: 'tiktok_comment_like',
        conversation_id: @conversation.id,
        inbox_id: @conversation.inbox_id,
        comment_id: origin.comment_id,
        video_id: origin.video_id,
        username: origin.username
      }.compact
    end

    def post_signed(endpoint, channel, body_hash, key)
      body = JSON.generate(body_hash)
      timestamp = Time.current.to_i.to_s
      signature = OpenSSL::HMAC.hexdigest('SHA256', channel.secret.to_s, "#{timestamp}.#{body}")
      headers = {
        'Content-Type' => 'application/json',
        'Idempotency-Key' => key,
        'X-ATTO-Timestamp' => timestamp,
        'X-ATTO-Signature' => "sha256=#{signature}"
      }
      return @http.call(endpoint, body, headers) if @http

      uri = URI.parse(endpoint)
      Net::HTTP.start(uri.host, uri.port, use_ssl: uri.scheme == 'https',
                                          open_timeout: TIMEOUT_SECONDS, read_timeout: TIMEOUT_SECONDS) do |http|
        http.post(uri.request_uri, body, headers)
      end
    end

    def handle_response(response, key)
      code = response.code.to_i
      parsed = JSON.parse(response.body.to_s) rescue {}
      if code.between?(200, 299) && %w[liked already_liked].include?(parsed['status'].to_s)
        mark_state('liked', key)
        return Result.new(ok: true, state: 'liked')
      end

      reason = parsed['error'].to_s.strip
      reason = 'A ponte não confirmou a curtida. Tente de novo em instantes.' if reason.blank? || reason.length > 180
      failure(reason, state: 'pending')
    end

    def failure(message, state: nil)
      Result.new(ok: false, state: state || attrs['tiktok_comment_like_state'], error: message)
    end
  end
end
