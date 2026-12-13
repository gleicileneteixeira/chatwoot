# frozen_string_literal: true

module AiHub
  # IA de resgate: conversa esperando além do tempo configurado, sem
  # resposta humana depois da última mensagem do cliente, ganha uma
  # resposta da IA pelo Hub (nunca chave direta), limitada à base de
  # conhecimento quando configurado. Cada tentativa fica registrada.
  class RescueService
    NO_ANSWER = 'SEM_RESPOSTA'

    def initialize(config)
      @config = config
    end

    def perform
      cutoff = @config.wait_minutes.minutes.ago
      conversations(cutoff).find_each { |conversation| rescue_conversation(conversation) }
    end

    private

    def conversations(cutoff)
      @config.account.conversations
             .where(inbox_id: @config.inbox_id, status: :open)
             .where.not(waiting_since: nil)
             .where(waiting_since: ..cutoff)
             .order(:waiting_since).limit(50)
    end

    def rescue_conversation(conversation)
      last_incoming = conversation.messages.incoming.where(private: false).order(:created_at).last
      return if last_incoming.blank?
      # Humano (ou qualquer saída) já respondeu depois: não responde de novo.
      return if conversation.messages.outgoing.where('created_at > ?', last_incoming.created_at).exists?
      return if AiRescueLog.exists?(ai_rescue_config_id: @config.id, last_incoming_message_id: last_incoming.id)

      history = conversation.messages.where(private: false).where.not(content: [nil, ''])
                            .order(created_at: :desc).limit(@config.history_limit).reverse
      chunks = KnowledgeSearch.new(@config.ai_knowledge_documents.where(status: 'ready'))
                              .chunks_for(last_incoming.content.to_s)

      if @config.strict_knowledge && chunks.empty?
        return finish(conversation, last_incoming, nil, 'nada relevante na base de conhecimento')
      end

      result = Router.chat(feature: nil, account: @config.account,
                           messages: build_messages(conversation, history, chunks),
                           max_output_tokens: 600)
      if result[:error].present? || result[:message].blank?
        return log(conversation, last_incoming, 'error', result[:error].presence || 'IA sem resposta', nil, nil)
      end

      answer = result[:message].strip
      if answer.include?(NO_ANSWER)
        return finish(conversation, last_incoming, nil, 'IA não achou a resposta na base')
      end

      message = send_message(conversation, answer)
      log(conversation, last_incoming, 'answered',
          "esperando há mais de #{@config.wait_minutes} min; trechos da base: #{chunks.size}; modelo #{result[:model]}",
          answer, message)
    rescue StandardError => e
      Rails.logger.error("[ai-rescue] config=#{@config.id} conversation=#{conversation.id} #{e.class}: #{e.message}")
      log(conversation, last_incoming, 'error', e.message, nil, nil) if last_incoming.present?
    end

    # Sem resposta na base: mensagem de espera configurada ou silêncio.
    def finish(conversation, last_incoming, _answer, reason)
      if @config.fallback_message.present?
        message = send_message(conversation, @config.fallback_message)
        log(conversation, last_incoming, 'fallback', reason, @config.fallback_message, message)
      else
        log(conversation, last_incoming, 'skipped', reason, nil, nil)
      end
    end

    def send_message(conversation, text)
      message = Messages::MessageBuilder.new(
        nil, conversation,
        { content: text, private: false,
          content_attributes: { ai_rescue: true, ai_rescue_config_id: @config.id } }
      ).perform
      # Marca visível para a equipe de que quem respondeu foi a IA.
      Messages::MessageBuilder.new(
        nil, conversation,
        { content: '🤖 IA de resgate respondeu (ninguém tinha respondido no tempo configurado).',
          private: true, content_attributes: { ai_rescue: true } }
      ).perform
      message
    end

    def log(conversation, last_incoming, status, reason, response, message)
      AiRescueLog.create!(
        account: @config.account, ai_rescue_config: @config, conversation: conversation,
        last_incoming_message_id: last_incoming.id, message_id: message&.id,
        status: status, reason: reason.to_s.truncate(500), response: response
      )
    rescue ActiveRecord::RecordNotUnique
      nil
    end

    def build_messages(conversation, history, chunks)
      system = [
        'Você é a IA de resgate do atendimento: o cliente está esperando resposta humana há tempo demais.',
        @config.prompt.presence,
        (@config.strict_knowledge ? "Responda SOMENTE com informações da base de conhecimento abaixo. Se a resposta não estiver na base, responda exatamente #{NO_ANSWER} e nada mais. Nunca invente." : 'Use a base de conhecimento abaixo como referência principal.'),
        "Base de conhecimento:\n#{chunks.join("\n---\n")}",
        board_context(conversation)
      ].compact.join("\n\n")

      [{ role: 'system', content: system }] +
        history.map do |message|
          { role: message.incoming? ? 'user' : 'assistant', content: message.content.to_s }
        end
    end

    # Consulta a esteira de Leads (coluna) e a de Negócios do contato.
    def board_context(conversation)
      parts = []
      if @config.consult_leads
        column = conversation.lead_column&.name || conversation.status
        parts << "Esteira de Leads: conversa na coluna #{column}, caixa #{conversation.inbox.name}."
      end
      if @config.consult_deals
        deals = @config.account.deals.where(contact_id: conversation.contact_id)
                       .includes(:pipeline, :stage).order(updated_at: :desc).limit(5)
        deals.each do |deal|
          value = deal.amount_in_cents.present? ? "R$ #{format('%.2f', deal.amount_in_cents / 100.0)}" : 'sem valor'
          parts << "Negócio: #{deal.name} | funil #{deal.pipeline.name} | etapa #{deal.stage.name} | #{value} | status #{deal.status}."
        end
      end
      parts.presence&.join("\n")
    end
  end
end
