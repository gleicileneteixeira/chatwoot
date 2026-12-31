# frozen_string_literal: true

# Trava de entrada da caixa TikTok Lite (ordem da Gleice, 2026-12-24):
# leitura/status do robô NÃO cria conversa, e sem identificador do TikTok
# não se cria contato/conversa. Aviso de robô e DM sem identidade são
# rejeitados na porta (422), com registro em log sem token/cookies, sem
# apagar nada do que já existe. WhatsApp e canais comuns não passam aqui.
module Conversations
  class TiktokIngressGuard
    ROBOT_PATTERNS = [
      /leu lista de conversas/i,
      /\A\s*(atto|robô|robo|bridge|ponte|tiktok[- ]?bridge)\s*[:\-]\s*(leu|status|conectad|desconectad|online|offline|heartbeat|ping|sincroniz)/i,
      /\A\s*\d{2}:\d{2}:\d{2}\s*:\s*atto\s*:/i
    ].freeze

    IDENTIFIER_KEYS = %w[
      tiktok_username username tiktok_user_id user_id
      tiktok_chat_id chat_id tiktok_id
    ].freeze

    def self.robot_notice?(*texts)
      texts.compact.any? do |text|
        value = text.to_s.strip
        value.present? && ROBOT_PATTERNS.any? { |pattern| pattern.match?(value) }
      end
    end

    # Identificador válido: @, id do usuário ou id da conversa (chat id)
    # nos campos do contrato. Nome/texto da mensagem nunca é identificador.
    def self.identifier_present?(*hashes)
      hashes.compact.any? do |hash|
        attrs = hash.respond_to?(:to_h) ? hash.to_h.deep_stringify_keys : {}
        IDENTIFIER_KEYS.any? { |key| attrs[key].to_s.strip.present? } ||
          attrs.dig('social_profiles', 'tiktok').to_s.strip.present?
      end
    end

    def self.kind_of(hash)
      attrs = hash.respond_to?(:to_h) ? hash.to_h.deep_stringify_keys : {}
      value = (attrs['tiktok_kind'] || attrs['kind'] || attrs['type']).to_s.strip.downcase
      return 'comment' if %w[comment comments comentario comentário].include?(value)
      return 'dm' if %w[dm direct direct_message private privado mensagem].include?(value)

      nil
    end

    def self.comment_id_of(hash)
      attrs = hash.respond_to?(:to_h) ? hash.to_h.deep_stringify_keys : {}
      (attrs['tiktok_comment_id'] || attrs['comment_id']).to_s.strip.presence
    end

    # Comentário sem comment_id não entra: sem ele não dá para responder
    # em cima do comentário certo nem separar um comentário do outro.
    def self.comment_without_id?(*hashes)
      hashes.compact.any? { |h| kind_of(h) == 'comment' } &&
        hashes.compact.none? { |h| comment_id_of(h).present? }
    end

    # DM e comentário são conversas SEPARADAS: mensagem de um tipo (ou de
    # outro comment_id) não entra na conversa do outro.
    def self.kind_mismatch?(conversation_attrs, message_attrs)
      conv_kind = kind_of(conversation_attrs)
      msg_kind = kind_of(message_attrs)
      return true if conv_kind.present? && msg_kind.present? && conv_kind != msg_kind
      return false unless conv_kind == 'comment' && msg_kind == 'comment'

      conv_id = comment_id_of(conversation_attrs)
      msg_id = comment_id_of(message_attrs)
      conv_id.present? && msg_id.present? && conv_id != msg_id
    end

    def self.reject!(inbox:, reason:, detail: nil)
      Rails.logger.warn(
        "[TiktokIngressGuard] rejeitado inbox_id=#{inbox&.id} motivo=#{reason}#{detail ? " detalhe=#{detail}" : ''}"
      )
      { error: reason, detail: detail }.compact
    end
  end
end
