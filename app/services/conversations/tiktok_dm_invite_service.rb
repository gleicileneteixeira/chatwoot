# frozen_string_literal: true

require 'net/http'
require 'openssl'
require 'uri'
require 'json'
require 'digest'

# "Chamar no DM": a partir de uma conversa de COMENTÁRIO do TikTok, enviar
# UMA mensagem manual (clique da atendente, nunca automática) para o DM da
# mesma pessoa. A DM nasce/reaproveita conversa SEPARADA (kind=dm) na ponte;
# nada é postado na conversa do comentário.
#
# Contrato seguro com a ponte:
#   POST {origem do webhook_url da caixa}/tiktok/dm/invite
#   Headers: Idempotency-Key, X-ATTO-Timestamp,
#            X-ATTO-Signature: sha256=HMAC(secret, "ts.body")
#   Body: {event:"tiktok_dm_invite", conversation_id, inbox_id, comment_id,
#          video_id, username, mention:"@maria.cnh", text}
#   Ponte valida assinatura/janela, confere que username é o dono do
#   comment_id, deduplica pela Idempotency-Key para sempre, envia no máximo
#   uma vez e responde 200 {status:"sent"|"already_sent",
#   dm_conversation_id?}. Erro: {error:"motivo em português"}.
#
# Idempotência: texto+chave guardados na conversa antes de chamar; enviado
# não chama de novo; timeout/incerto fica pending com a MESMA chave e o
# MESMO texto — tentar de novo não duplica. Texto diferente depois de
# enviado é recusado (um convite por comentário).
module Conversations
  class TiktokDmInviteService
    Result = Struct.new(:ok, :state, :error, :dm_conversation_id, keyword_init: true)
    TIMEOUT_SECONDS = 10
    MAX_TEXT_LENGTH = 150

    def initialize(conversation:, text:, user: nil, http: nil)
      @conversation = conversation
      @text = text.to_s.strip
      @user = user
      @http = http
    end

    def perform
      origin = TiktokOrigin.from(@conversation)
      return failure('Chamar no DM só existe em conversa de comentário do TikTok.') unless origin.comment?
      if origin.username.blank? || origin.comment_id.blank?
        return failure('Este comentário não tem @ ou identificador do TikTok, então não é seguro chamar no DM.')
      end
      return failure('Escreva a mensagem do DM antes de enviar.') if @text.blank?
      if @text.length > MAX_TEXT_LENGTH
        return failure("A mensagem do DM pode ter no máximo #{MAX_TEXT_LENGTH} caracteres.")
      end
      return Result.new(ok: true, state: 'sent', dm_conversation_id: attrs['tiktok_dm_conversation_id']) if sent?

      channel = @conversation.inbox&.channel
      endpoint = bridge_endpoint(channel)
      return failure('A ponte do TikTok não está configurada nesta caixa.') if endpoint.blank?

      key = idempotency_key(origin)
      # Pending anterior: mesmo texto e mesma chave, nunca um segundo envio.
      text_to_send = attrs['tiktok_dm_invite_state'] == 'pending' ? attrs['tiktok_dm_invite_text'].presence || @text : @text
      mark_state('pending', key, text_to_send)
      response = post_signed(endpoint, channel, payload(origin, text_to_send), key)
      handle_response(response, key, text_to_send)
    rescue Net::OpenTimeout, Net::ReadTimeout, Timeout::Error
      failure('A ponte demorou para confirmar o DM. Toque em tentar de novo — não vai enviar duas vezes.', state: 'pending')
    rescue StandardError => e
      Rails.logger.warn("[TiktokDmInvite] conversation_id=#{@conversation.id} erro=#{e.class}")
      failure('Não consegui chamar no DM agora. Tente de novo em instantes.', state: 'pending')
    end

    private

    def attrs
      (@conversation.additional_attributes || {}).deep_stringify_keys
    end

    def sent?
      attrs['tiktok_dm_invite_state'] == 'sent' || attrs['tiktok_dm_invite_sent_at'].present?
    end

    def idempotency_key(origin)
      attrs['tiktok_dm_invite_key'].presence ||
        "atto-dm-invite-#{@conversation.account_id}-#{@conversation.id}-#{origin.comment_id}-#{Digest::SHA256.hexdigest(@text)[0, 12]}"
    end

    def mark_state(state, key, text, dm_conversation_id: nil)
      merged = attrs.merge(
        'tiktok_dm_invite_state' => state,
        'tiktok_dm_invite_key' => key,
        'tiktok_dm_invite_text' => text
      )
      if state == 'sent'
        merged['tiktok_dm_invite_sent_at'] = Time.current.iso8601
        merged['tiktok_dm_invite_by'] = @user&.id if @user
        merged['tiktok_dm_conversation_id'] = dm_conversation_id if dm_conversation_id.present?
      end
      @conversation.update!(additional_attributes: merged)
    end

    def bridge_endpoint(channel)
      webhook = channel&.webhook_url.to_s.strip
      return nil if webhook.blank?

      uri = URI.parse(webhook)
      return nil unless %w[http https].include?(uri.scheme) && uri.host.present?

      "#{uri.scheme}://#{uri.host}#{uri.port && uri.port != uri.default_port ? ":#{uri.port}" : ''}/tiktok/dm/invite"
    rescue URI::InvalidURIError
      nil
    end

    def payload(origin, text)
      {
        event: 'tiktok_dm_invite',
        conversation_id: @conversation.id,
        inbox_id: @conversation.inbox_id,
        comment_id: origin.comment_id,
        video_id: origin.video_id,
        username: origin.username,
        mention: "@#{origin.username}",
        text: text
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

    def handle_response(response, key, text)
      code = response.code.to_i
      parsed = JSON.parse(response.body.to_s) rescue {}
      if code.between?(200, 299) && %w[sent already_sent].include?(parsed['status'].to_s)
        mark_state('sent', key, text, dm_conversation_id: parsed['dm_conversation_id'])
        return Result.new(ok: true, state: 'sent', dm_conversation_id: parsed['dm_conversation_id'])
      end

      reason = parsed['error'].to_s.strip
      reason = 'A ponte não confirmou o envio do DM. Tente de novo em instantes.' if reason.blank? || reason.length > 180
      failure(reason, state: 'pending')
    end

    def failure(message, state: nil)
      Result.new(ok: false, state: state || attrs['tiktok_dm_invite_state'], error: message)
    end
  end
end
