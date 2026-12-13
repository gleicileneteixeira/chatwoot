module ConversationFlows
  # Ponto único de disparo da automação robusta (136): mensagens,
  # conversa, kanban e etiqueta. Nunca levanta exceção para quem
  # chamou (listener, callback do negócio): automação ruim não pode
  # quebrar atendimento nem movimentação de card.
  class TriggerService
    class << self
      def message_created(message)
        return if message.blank? || message.private? || message.activity?
        # Proteção contra loop: mensagem criada pela própria automação
        # (fluxo ou regra nativa) não dispara automação de novo.
        attrs = message.content_attributes || {}
        return if attrs['conversation_flow_id'].present? || attrs['automation_rule_id'].present? || attrs['kanban_stage_automation'].present?

        trigger = message.incoming? ? 'message_received' : 'message_sent'
        return unless message.incoming? || message.outgoing?

        conversation = message.conversation
        # Resposta do cliente retoma fluxo esperando antes de disparar
        # gatilhos novos de mensagem recebida.
        resume_waiting(conversation, message.content.to_s) if message.incoming?
        fire(trigger, account: conversation.account, conversation: conversation, message: message)
      rescue StandardError => e
        Rails.logger.error("ConversationFlows::TriggerService message: #{e.message}")
      end

      def conversation_created(conversation)
        fire('conversation_created', account: conversation.account, conversation: conversation)
      rescue StandardError => e
        Rails.logger.error("ConversationFlows::TriggerService conversation_created: #{e.message}")
      end

      def conversation_updated(conversation, changed_attributes)
        return if changed_attributes.blank?

        if changed_attributes.key?('status')
          fire('conversation_status_changed', account: conversation.account, conversation: conversation,
                                               status: conversation.status)
        end
        if changed_attributes.key?('lead_column_id') && conversation.lead_column_id.present?
          fire('lead_column_changed', account: conversation.account, conversation: conversation,
                                       lead_column_id: conversation.lead_column_id)
        end
        return unless changed_attributes.key?('label_list')

        raw_before = changed_attributes['label_list']&.first
        before = (raw_before.is_a?(Array) ? raw_before : raw_before.to_s.split(',')).map { |l| l.to_s.strip }
        after = conversation.label_list.map(&:to_s)
        (after - before).each do |label|
          fire('label_added', account: conversation.account, conversation: conversation, label: label)
        end
      rescue StandardError => e
        Rails.logger.error("ConversationFlows::TriggerService conversation_updated: #{e.message}")
      end

      # Tarefa do negócio venceu (chamado pelo job de lembrete, uma
      # vez por tarefa, junto do aviso ao responsável).
      def deal_task_overdue(event)
        deal = event&.deal
        return if deal.blank?

        conversation = deal.conversation || deal.contact&.conversations&.order(:updated_at)&.last
        fire('deal_task_overdue', account: deal.account, conversation: conversation, deal: deal)
      rescue StandardError => e
        Rails.logger.error("ConversationFlows::TriggerService deal_task_overdue: #{e.message}")
      end

      def deal_event(deal, trigger)
        return if deal.blank?

        conversation = deal.conversation || deal.contact&.conversations&.order(:updated_at)&.last
        fire(trigger, account: deal.account, conversation: conversation, deal: deal)
      rescue StandardError => e
        Rails.logger.error("ConversationFlows::TriggerService deal_event: #{e.message}")
      end

      private

      def resume_waiting(conversation, content)
        run = ConversationFlowRun.waiting.where(conversation: conversation).order(:updated_at).first
        return false if run.blank?

        ExecutorService.new(run.conversation_flow, conversation, run: run, deal: run.deal).resume(content)
        true
      end

      def fire(trigger, account:, conversation: nil, deal: nil, message: nil, label: nil, status: nil, lead_column_id: nil)
        return if account.blank?

        ConversationFlow.active.where(account: account, trigger_type: trigger).find_each do |flow|
          next unless flow.applies_to?(conversation)
          unless flow.trigger_matches?(message: message, conversation: conversation, deal: deal, label: label, status: status,
                                       lead_column_id: lead_column_id)
            next
          end

          variables = {}
          if message.present?
            variables['mensagem'] = message.content.to_s
            if message.incoming?
              variables['mensagem_recebida'] = message.content.to_s
              variables['last_reply'] = message.content.to_s
            else
              variables['mensagem_enviada'] = message.content.to_s
              variables['last_sent'] = message.content.to_s
            end
          end
          variables['etiqueta'] = label.to_s if label.present?
          ExecutorService.new(flow, conversation, deal: deal, variables: variables).start
        rescue StandardError => e
          Rails.logger.error("ConversationFlow #{flow.id} trigger #{trigger} failed: #{e.message}")
        end
      end
    end
  end
end
