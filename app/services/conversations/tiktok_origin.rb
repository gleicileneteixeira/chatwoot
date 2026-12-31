# frozen_string_literal: true

# Origem TikTok de uma conversa (DM ou comentário), lida com tolerância dos
# additional_attributes que a ponte manda. Contrato canônico (a ponte deve
# mandar estas chaves; aliases antigos são aceitos na leitura):
#
#   conversation.additional_attributes:
#     tiktok_kind:        "dm" | "comment"
#     tiktok_username:    "maria.cnh" (sem @)
#     tiktok_comment_id:  id do comentário original (só comment)
#     tiktok_video_id:    id do vídeo (só comment)
#     tiktok_video_title: título do vídeo (só comment, opcional)
#     tiktok_video_url:   link do vídeo/post (só comment, opcional)
#     tiktok_post_url:    alias do link do post (só comment, opcional)
#     tiktok_comment_url: link direto do comentário (só comment, opcional)
#     tiktok_studio_url:  link do TikTok Studio/comentários (opcional;
#                         sem ele, comentário cai no Studio padrão)
#   contact.additional_attributes:
#     tiktok_username / social_profiles.tiktok / username
#   message.additional_attributes: as mesmas chaves tiktok_* da conversa,
#     quando a origem é daquela mensagem específica (vence a da conversa).
#
# Sem tiktok_kind a origem NÃO é inventada: kind fica nil e quem exibe cai
# para nome do contato + nome da caixa.
module Conversations
  class TiktokOrigin
    CHANNEL_TYPES = %w[Channel::Tiktok Channel::TiktokLite].freeze
    DM_VALUES = %w[dm direct direct_message private privado mensagem].freeze
    COMMENT_VALUES = %w[comment comments comentario comentário].freeze

    attr_reader :kind, :username, :comment_id, :video_id, :video_title, :video_url, :post_url, :comment_url, :studio_url,
                :chat_id, :user_id, :conversation_url

    STUDIO_COMMENT_URL = 'https://www.tiktok.com/tiktokstudio/comment'

    def self.from(conversation, message = nil)
      new(conversation, message)
    end

    def initialize(conversation, message = nil)
      @conversation = conversation
      contact_attrs = hash_attrs(conversation&.contact&.additional_attributes)
      conversation_attrs = hash_attrs(conversation&.additional_attributes)
      message_attrs = hash_attrs(message&.additional_attributes)
      @attrs = contact_attrs.merge(conversation_attrs).merge(message_attrs)
      @kind = normalize_kind(first_present(%w[tiktok_kind kind type origin_type]))
      @username = normalize_username(
        first_present(%w[tiktok_username username]) ||
          @attrs.dig('social_profiles', 'tiktok') ||
          contact_attrs.dig('social_profiles', 'tiktok')
      )
      @comment_id = first_present(%w[tiktok_comment_id comment_id original_comment_id reply_to_comment_id])
      @video_id = first_present(%w[tiktok_video_id video_id])
      @video_title = first_present(%w[tiktok_video_title video_title])
      @video_url = first_present(%w[tiktok_video_url video_url tiktok_post_url post_url])
      @post_url = first_present(%w[tiktok_post_url post_url]) || @video_url
      @comment_url = first_present(%w[tiktok_comment_url comment_url])
      @studio_url = first_present(%w[tiktok_studio_url studio_url])
      @chat_id = first_present(%w[tiktok_chat_id chat_id])
      @user_id = first_present(%w[tiktok_user_id user_id tiktok_id])
      # Link direto da conversa no TikTok, guardado pela ponte/extensão
      # ao ler a DM. Sem ele não há URL pública provada por chat_id:
      # o clique cai no perfil como último recurso.
      @conversation_url = first_present(%w[tiktok_conversation_url conversation_url])
    end

    def tiktok?
      CHANNEL_TYPES.include?(@conversation&.inbox&.channel_type) || kind.present?
    end

    # Identidade suficiente para responder com segurança: @, id do
    # usuário ou id da conversa. Sem isso, conversa antiga não recebe
    # resposta (não é seguro adivinhar o destinatário).
    def identified?
      username.present? || user_id.present? || chat_id.present?
    end

    def comment?
      kind == 'comment'
    end

    def dm?
      kind == 'dm'
    end

    # "TikTok DM" / "TikTok Comentário"; nil quando a ponte não mandou o tipo.
    # Comentário NUNCA é chamado de DM: são conversas separadas.
    def label
      return 'TikTok DM' if dm?
      return 'TikTok Comentário' if comment?

      nil
    end

    # Campo separado e claro para cabeçalho/lista/notificação.
    def field_label
      return '💬 Comentário no post' if comment?
      return '✉️ DM' if dm?

      nil
    end

    # Clique no símbolo/palavra "tiktok" abaixo do nome:
    # comentário -> link guardado do comentário, senão Studio guardado,
    # senão Studio padrão de comentários. DM -> conversa guardada,
    # senão perfil. Sem @ e sem link, nil (nenhum link quebrado).
    def open_url
      if comment?
        comment_url || studio_url || STUDIO_COMMENT_URL
      else
        conversation_url || (username.present? ? "https://www.tiktok.com/@#{username}" : nil)
      end
    end

    def open_label
      return 'Abrir comentário no TikTok Studio' if comment?
      return 'Abrir conversa no TikTok' if conversation_url.present?

      'Abrir perfil no TikTok'
    end

    def mention
      username.present? ? "@#{username}" : nil
    end

    # Referências que voltam para a ponte no webhook da resposta, para ela
    # postar em cima do comentário original marcando o @ da pessoa.
    def reply_context
      return nil unless tiktok?

      {
        channel: 'tiktok',
        kind: kind,
        username: username,
        mention: mention,
        comment_id: comment_id,
        video_id: video_id,
        video_title: video_title,
        video_url: video_url,
        post_url: post_url,
        comment_url: comment_url,
        studio_url: comment? ? (studio_url || STUDIO_COMMENT_URL) : studio_url,
        open_url: open_url,
        chat_id: chat_id,
        user_id: user_id,
        conversation_url: conversation_url
      }.compact.presence
    end

    private

    def hash_attrs(value)
      value.is_a?(Hash) ? value.deep_stringify_keys : {}
    end

    def first_present(keys)
      keys.each do |key|
        value = @attrs[key]
        return value.to_s.strip if value.present?
      end
      nil
    end

    def normalize_kind(value)
      normalized = value.to_s.strip.downcase
      return 'dm' if DM_VALUES.include?(normalized)
      return 'comment' if COMMENT_VALUES.include?(normalized)

      nil
    end

    def normalize_username(value)
      username = value.to_s.strip.sub(/\A@/, '')
      username.presence
    end
  end
end
