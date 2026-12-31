# frozen_string_literal: true

require 'securerandom'

# Ação combinada manual na conversa de COMENTÁRIO do TikTok:
#   1) curtir o comentário
#   2) responder o comentário (mensagem de saída na conversa, que sai pela
#      ponte com reply_context amarrado ao comment_id, igual à resposta
#      normal pelo compositor)
#   3) chamar a pessoa no DM (conversa separada kind=dm)
#
# Nunca automática: só roda no clique da atendente, com os dois textos
# editáveis aprovados no modal. Ordem segura: se um passo falha, os
# seguintes NÃO são tentados e o estado parcial fica guardado na conversa
# em português. Tentar de novo retoma só do passo que faltou — curtida e
# DM reaproveitam os serviços idempotentes próprios e a resposta reaproveita
# a MESMA mensagem (id + token guardados), sem duplicar nada.
#
# Os textos ficam travados no primeiro clique: retry usa os mesmos textos
# aprovados, nunca um texto trocado no meio do caminho.
module Conversations
  class TiktokCommentComboService
    Result = Struct.new(:ok, :state, :steps, :error, :reply_message_id,
                        :dm_conversation_id, keyword_init: true)
    MAX_TEXT_LENGTH = 150

    def initialize(conversation:, reply_text:, dm_text:, user: nil,
                   like_service: nil, dm_service: nil, reply_creator: nil)
      @conversation = conversation
      @reply_text = reply_text.to_s.strip
      @dm_text = dm_text.to_s.strip
      @user = user
      @like_service = like_service
      @dm_service = dm_service
      @reply_creator = reply_creator
    end

    def perform
      origin = TiktokOrigin.from(@conversation)
      unless origin.comment?
        return failure('Responder, curtir e chamar no DM só existe em conversa de comentário do TikTok.')
      end
      if origin.comment_id.blank? || origin.username.blank?
        return failure('Este comentário não tem @ ou identificador do TikTok, então não é seguro responder, curtir e chamar no DM.')
      end
      return done_result if combo_done?

      # Texto inválido não trava nada: valida antes de gravar no primeiro
      # clique, para ela poder corrigir e clicar de novo.
      unless attrs['tiktok_comment_combo_reply_text'].present?
        error = validate_texts
        return failure(error) if error
      end
      claim_texts!
      error = validate_texts
      return failure(error) if error

      steps = initial_steps

      # 1) Curtir
      unless steps['like'] == 'liked'
        result = like_service.perform
        unless result.ok
          steps['like'] = 'pending'
          return partial(steps, "Curtir falhou: #{result.error} Responder e chamar no DM ainda não foram tentados.")
        end
        steps['like'] = 'liked'
        persist!(steps)
      end

      # 2) Responder o comentário
      unless steps['reply'] == 'sent'
        reply_error = perform_reply(steps)
        return partial(steps, reply_error) if reply_error

        steps['reply'] = 'sent'
        persist!(steps)
      end

      # 3) Chamar no DM
      unless steps['dm'] == 'sent'
        result = dm_service.perform
        unless result.ok
          steps['dm'] = 'pending'
          return partial(steps, "Curtido e respondido. Chamar no DM falhou: #{result.error} Tentar de novo só chama no DM, sem repetir curtida nem resposta.")
        end
        steps['dm'] = 'sent'
        @dm_conversation_id = result.dm_conversation_id
      end

      persist!(steps, done: true)
      done_result(steps)
    rescue StandardError => e
      Rails.logger.warn("[TiktokCommentCombo] conversation_id=#{@conversation.id} erro=#{e.class}")
      partial(current_steps, 'Não consegui concluir agora. O que já foi feito não se repete — tente de novo em instantes.')
    end

    private

    def attrs
      (@conversation.additional_attributes || {}).deep_stringify_keys
    end

    def combo_done?
      attrs['tiktok_comment_combo_state'] == 'done'
    end

    def current_steps
      stored = attrs['tiktok_comment_combo_steps']
      stored = {} unless stored.is_a?(Hash)
      {
        'like' => stored['like'] || (like_done? ? 'liked' : 'waiting'),
        'reply' => stored['reply'] || 'waiting',
        'dm' => stored['dm'] || (dm_done? ? 'sent' : 'waiting')
      }
    end

    def initial_steps
      steps = current_steps
      steps['like'] = 'liked' if like_done?
      steps['dm'] = 'sent' if dm_done?
      steps
    end

    def like_done?
      attrs['tiktok_comment_like_state'] == 'liked' || attrs['tiktok_comment_liked_at'].present?
    end

    def dm_done?
      attrs['tiktok_dm_invite_state'] == 'sent' || attrs['tiktok_dm_invite_sent_at'].present?
    end

    # Primeiro clique trava textos + token da resposta. Retry (mesmo de
    # outra aba) lê os guardados e não troca o que já foi aprovado.
    def claim_texts!
      @conversation.with_lock do
        current = attrs
        if current['tiktok_comment_combo_reply_text'].present?
          @reply_text = current['tiktok_comment_combo_reply_text']
          @dm_text = current['tiktok_comment_combo_dm_text'].presence || @dm_text
        else
          @conversation.update!(additional_attributes: current.merge(
            'tiktok_comment_combo_state' => 'partial',
            'tiktok_comment_combo_reply_text' => @reply_text,
            'tiktok_comment_combo_dm_text' => @dm_text,
            'tiktok_comment_combo_token' => SecureRandom.uuid
          ))
        end
      end
    end

    def validate_texts
      return 'Escreva a resposta do comentário antes de enviar.' if @reply_text.blank?
      if @reply_text.length > MAX_TEXT_LENGTH
        return "A resposta do comentário pode ter no máximo #{MAX_TEXT_LENGTH} caracteres."
      end
      return 'Escreva a mensagem do DM antes de enviar.' if @dm_text.blank?
      return "A mensagem do DM pode ter no máximo #{MAX_TEXT_LENGTH} caracteres." if @dm_text.length > MAX_TEXT_LENGTH

      nil
    end

    def like_service
      @like_service ||= TiktokCommentLikeService.new(conversation: @conversation, user: @user)
    end

    def dm_service
      @dm_service ||= TiktokDmInviteService.new(conversation: @conversation, text: @dm_text, user: @user)
    end

    # Devolve nil em sucesso ou o motivo em português. A resposta é a
    # mensagem de saída normal da conversa: a ponte recebe message_created
    # com reply_context (comment_id/@) e confirma entrega como sempre;
    # falha de entrega aparece na bolha com tentar de novo, sem duplicar.
    def perform_reply(steps)
      existing = find_reply_message
      if existing
        store_reply_message_id(existing.id)
        return nil if %w[delivered read sent progress].include?(existing.status.to_s)

        # Falhou na ponte: reenvia a MESMA mensagem e para aqui, sem
        # chamar no DM por cima de uma resposta que não chegou.
        redeliver(existing)
        steps['reply'] = 'pending'
        return 'Curtido. A resposta ao comentário ainda não foi confirmada pela ponte e foi reenviada sem duplicar. ' \
               'Chamar no DM ainda não foi tentado — tente de novo em instantes.'
      end

      message = create_reply_message
      store_reply_message_id(message.id)
      nil
    rescue StandardError => e
      Rails.logger.warn("[TiktokCommentCombo] resposta conversation_id=#{@conversation.id} erro=#{e.class}")
      # Se a mensagem foi gravada antes do erro, o token a encontra no
      # retry e nada é criado de novo.
      steps['reply'] = 'pending'
      'Curtido. Não consegui responder o comentário agora. Chamar no DM ainda não foi tentado — tente de novo, sem repetir a curtida.'
    end

    def find_reply_message
      stored_id = attrs['tiktok_comment_combo_reply_message_id']
      message = @conversation.messages.find_by(id: stored_id) if stored_id.present?
      return message if message

      token = attrs['tiktok_comment_combo_token']
      return nil if token.blank?

      @conversation.messages
                   .where("content_attributes ->> 'tiktok_comment_combo_token' = ?", token)
                   .first
    rescue StandardError
      nil
    end

    def create_reply_message
      return @reply_creator.call(@conversation, @reply_text, @user) if @reply_creator

      Messages::MessageBuilder.new(
        @user,
        @conversation,
        {
          content: @reply_text,
          message_type: 'outgoing',
          private: false,
          content_attributes: { 'tiktok_comment_combo_token' => attrs['tiktok_comment_combo_token'] }
        }
      ).perform
    end

    def store_reply_message_id(message_id)
      return if attrs['tiktok_comment_combo_reply_message_id'] == message_id

      @conversation.update!(additional_attributes: attrs.merge(
        'tiktok_comment_combo_reply_message_id' => message_id
      ))
    end

    def redeliver(message)
      channel = @conversation.inbox&.channel
      return if channel.blank? || channel.webhook_url.blank?

      payload = message.webhook_data.merge(event: 'message_created')
      WebhookJob.perform_later(channel.webhook_url, payload, :api_inbox_webhook, secret: channel.secret)
      if defined?(Messages::BridgeDeliveryTimeoutJob)
        Messages::BridgeDeliveryTimeoutJob.set(wait: Messages::BridgeDeliveryTimeoutJob::TIMEOUT).perform_later(message.id)
      end
    end

    def persist!(steps, done: false, error: nil)
      merged = attrs.merge(
        'tiktok_comment_combo_state' => done ? 'done' : 'partial',
        'tiktok_comment_combo_steps' => steps
      )
      merged['tiktok_comment_combo_error'] = error
      if done
        merged['tiktok_comment_combo_completed_at'] = Time.current.iso8601
        merged['tiktok_comment_combo_by'] = @user&.id if @user
      end
      @conversation.update!(additional_attributes: merged)
    end

    def done_result(steps = current_steps)
      Result.new(
        ok: true, state: 'done',
        steps: steps.merge('like' => 'liked', 'reply' => 'sent', 'dm' => 'sent'),
        reply_message_id: attrs['tiktok_comment_combo_reply_message_id'],
        dm_conversation_id: @dm_conversation_id || attrs['tiktok_dm_conversation_id']
      )
    end

    def partial(steps, error)
      persist!(steps, error: error)
      Result.new(
        ok: false, state: 'partial', steps: steps, error: error,
        reply_message_id: attrs['tiktok_comment_combo_reply_message_id'],
        dm_conversation_id: attrs['tiktok_dm_conversation_id']
      )
    end

    def failure(error)
      Result.new(ok: false, state: attrs['tiktok_comment_combo_state'] || 'error',
                 steps: current_steps, error: error)
    end
  end
end
