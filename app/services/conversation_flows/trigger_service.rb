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
        # (fluxo, regra nativa, campanha ou bot) não dispara automação
        # de novo — inclusive não dispara message_sent.
        attrs = (message.content_attributes || {}).with_indifferent_access
        return if attrs['conversation_flow_id'].present? || attrs['automation_rule_id'].present? ||
                  attrs['kanban_stage_automation'].present?
        return if (message.additional_attributes || {}).with_indifferent_access['campaign_id'].present?
        return if message.sender_type.in?(['AgentBot', 'Captain::Assistant'])

        trigger = message.incoming? ? 'message_received' : 'message_sent'
        return unless message.incoming? || message.outgoing?

        conversation = message.conversation
        # Resposta do cliente retoma fluxo esperando antes de disparar
        # gatilhos novos de mensagem recebida. O fluxo retomado (ou
        # encerrado pela palavra de saída) não redispara com a mesma
        # mensagem: o bot não volta por cima do humano.
        resumed_flow_id = resume_waiting(conversation, message.content.to_s) if message.incoming?
        fire(trigger, account: conversation.account, conversation: conversation, message: message,
                      exclude_flow_id: resumed_flow_id)
        # Primeira mensagem da pessoa nesta conversa dispara também
        # o gatilho próprio (fluxo diferente do message_received pode
        # rodar junto; o fluxo retomado não redispara com ela).
        return unless message.incoming? && first_incoming?(message)

        fire('first_message', account: conversation.account, conversation: conversation, message: message,
                              exclude_flow_id: resumed_flow_id, event_key: "first_message:message:#{message.id}")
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

      # Contato editado (name/email/phone_number/custom_attributes):
      # dispara para a conversa aberta mais recente do contato. Sem
      # conversa aberta, registra nas Execuções e não dispara. Só
      # etiqueta mudando não entra aqui (label_added já cobre) e
      # bloco de fluxo não edita esses campos, então não há cadeia;
      # teto por hora e uma execução ativa por conversa valem igual.
      CONTACT_UPDATED_FIELDS = %w[name email phone_number custom_attributes].freeze

      def contact_updated(contact, changed_attributes)
        return if contact.blank?
        return if (changed_keys(changed_attributes) & CONTACT_UPDATED_FIELDS).empty?

        conversation = contact.conversations.where(status: :open).order(updated_at: :desc).first
        if conversation.blank?
          record_contact_without_conversation(contact)
          return
        end
        fire('contact_updated', account: contact.account, conversation: conversation)
      rescue StandardError => e
        Rails.logger.error("ConversationFlows::TriggerService contact_updated: #{e.message}")
      end

      # Negócio editado (name/amount_in_cents/custom_attributes):
      # dispara com negócio + conversa. Etapa/status têm gatilhos
      # próprios (deal_moved_to_stage/deal_won/deal_lost) e ficam
      # fora daqui para não duplicar nem criar cadeia com os blocos
      # que movem card/mudam prioridade/responsável.
      DEAL_UPDATED_FIELDS = %w[name amount_in_cents custom_attributes].freeze

      def deal_updated(deal, changed_attributes)
        return if deal.blank?
        return if (changed_keys(changed_attributes) & DEAL_UPDATED_FIELDS).empty?

        conversation = deal.conversation || deal.contact&.conversations&.where(status: :open)&.order(updated_at: :desc)&.first
        fire('deal_updated', account: deal.account, conversation: conversation, deal: deal)
      rescue StandardError => e
        Rails.logger.error("ConversationFlows::TriggerService deal_updated: #{e.message}")
      end

      # Contato novo (contact.created já era despachado; faltava o
      # listener dos fluxos ouvir): dispara na conversa aberta mais
      # recente, se houver. Contato novo normalmente ainda não tem
      # conversa — quem chama no WhatsApp cria contato e conversa em
      # seguida, e este evento pode chegar antes — então sem conversa
      # grava run encerrado sem envio, uma vez por contato (dedupe),
      # sem ficar esperando a conversa aparecer: boas-vindas de quem
      # chama é first_message/conversation_created. Importação e
      # restauração de backup também criam contato e passam aqui.
      def contact_created(contact)
        return if contact.blank?

        conversation = contact.conversations.where(status: :open).order(updated_at: :desc).first
        event_key = "contact_created:contact:#{contact.id}"
        if conversation.blank?
          ConversationFlow.active.where(account: contact.account, trigger_type: 'contact_created').find_each do |flow|
            record_without_conversation(flow, event_key: event_key,
                                              entry: 'Não rodou: contato novo sem conversa aberta.')
          end
          return
        end
        fire('contact_created', account: contact.account, conversation: conversation, event_key: event_key)
      rescue StandardError => e
        Rails.logger.error("ConversationFlows::TriggerService contact_created: #{e.message}")
      end

      # Tarefa do negócio concluída (deal.task_completed já era
      # despachado pelo Event ao marcar done_at; faltava ouvir):
      # dispara com negócio + conversa (a do negócio, ou a mais
      # recente do contato). Dedupe por tarefa: reabrir e concluir
      # de novo não redispara. Tarefa de mensagem agendada também
      # conta, quando o envio a marca como concluída.
      def task_completed(task)
        deal = task&.deal
        return if deal.blank? || task.kind != 'activity' || !task.done?

        conversation = deal.conversation || deal.contact&.conversations&.order(:updated_at)&.last
        fire('task_completed', account: deal.account, conversation: conversation, deal: deal,
                               event_key: "task_completed:event:#{task.id}", variables: task_variables(task))
      rescue StandardError => e
        Rails.logger.error("ConversationFlows::TriggerService task_completed: #{e.message}")
      end

      # Disparo de evento com chave de dedupe (varreduras por tempo):
      # o mesmo evento nunca gera dois runs de verdade no mesmo
      # fluxo. retry_when_filtered: público/horário bloqueando não
      # grava run nem consome o evento; a próxima varredura tenta de
      # novo enquanto o evento ainda estiver valendo.
      def event_trigger(trigger, account:, conversation: nil, deal: nil, message: nil, event_key:, variables: {},
                        retry_when_filtered: false, only_flow_id: nil)
        fire(trigger, account: account, conversation: conversation, deal: deal, message: message,
                      event_key: event_key, variables: variables, retry_when_filtered: retry_when_filtered,
                      only_flow_id: only_flow_id)
      end

      # Run encerrado visível quando não há conversa para receber o
      # fluxo: nada é enviado. Com event_key, grava uma vez só por
      # evento (a varredura não inunda as Execuções). Sem conversa
      # não há caixa/atendente para filtrar, então público/horário
      # não são avaliados aqui — é só registro de visibilidade.
      def record_without_conversation(flow, entry:, event_key: nil, variables: {})
        return false unless flow.trigger_matches?
        return false if event_key.present? && event_already_fired?(flow, event_key)

        data = (variables || {}).merge('contact_without_conversation' => true,
                                       'log' => [{ 'at' => Time.current.iso8601, 'entry' => entry }])
        data['trigger_event_key'] = event_key if event_key.present?
        ConversationFlowRun.create!(account: flow.account, conversation_flow: flow, conversation: nil,
                                    status: 'completed', data: data)
        true
      rescue StandardError => e
        Rails.logger.error("ConversationFlow #{flow.id} record_without_conversation failed: #{e.message}")
        false
      end

      def deal_event(deal, trigger)
        return if deal.blank?

        conversation = deal.conversation || deal.contact&.conversations&.order(:updated_at)&.last
        fire(trigger, account: deal.account, conversation: conversation, deal: deal)
      rescue StandardError => e
        Rails.logger.error("ConversationFlows::TriggerService deal_event: #{e.message}")
      end

      private

      def changed_keys(changed_attributes)
        return [] unless changed_attributes.respond_to?(:keys)

        changed_attributes.keys.map(&:to_s)
      end

      # Registro visível quando o contato editado não tem conversa
      # aberta para receber o fluxo: run encerrado, nada enviado.
      def record_contact_without_conversation(contact)
        ConversationFlow.active.where(account: contact.account, trigger_type: 'contact_updated').find_each do |flow|
          record_without_conversation(flow, entry: 'Não rodou: contato editado sem conversa aberta.')
        end
      end

      # Dedupe por evento: já existe run de verdade deste fluxo com
      # a chave do evento no data. O índice único parcial em
      # (conversation_flow_id, data->>'trigger_event_key') garante
      # no banco mesmo com varreduras concorrentes; esta consulta
      # evita a tentativa e o erro no log.
      def event_already_fired?(flow, event_key)
        flow.runs.where("data->>'trigger_event_key' = ?", event_key).exists?
      end

      # Primeira mensagem da pessoa NESTA conversa (não do contato:
      # conversa nova do mesmo contato dispara de novo). Só incoming
      # de verdade conta; automação envia outgoing e já foi barrada
      # no message_created. Comparar por id menor é seguro mesmo se
      # a segunda mensagem chegar antes deste listener rodar.
      def first_incoming?(message)
        !message.conversation.messages.where(message_type: :incoming, private: false)
                .where('id < ?', message.id).exists?
      end

      def task_variables(task)
        {
          'tarefa.titulo' => task.title.to_s, 'task.title' => task.title.to_s,
          'tarefa.quando' => format_account_time(task.account, task.scheduled_at),
          'tarefa.concluida_em' => format_account_time(task.account, task.done_at)
        }
      end

      def format_account_time(account, time)
        return '' if time.blank?

        timezone = account.reporting_timezone.to_s
        timezone = 'America/Sao_Paulo' unless ActiveSupport::TimeZone[timezone].present?
        time.in_time_zone(timezone).strftime('%d/%m/%Y %H:%M')
      end

      # Devolve o id do fluxo retomado, para ele não redisparar com a
      # mesma mensagem (nem depois da palavra de saída).
      def resume_waiting(conversation, content)
        run = ConversationFlowRun.waiting.where(conversation: conversation).order(:updated_at).first
        return nil if run.blank?

        ExecutorService.new(run.conversation_flow, conversation, run: run, deal: run.deal).resume(content)
        run.conversation_flow_id
      end

      def fire(trigger, account:, conversation: nil, deal: nil, message: nil, label: nil, status: nil, lead_column_id: nil,
               exclude_flow_id: nil, event_key: nil, variables: {}, retry_when_filtered: false, only_flow_id: nil)
        return if account.blank?

        ConversationFlow.active.where(account: account, trigger_type: trigger).find_each do |flow|
          next if only_flow_id.present? && flow.id != only_flow_id
          next if exclude_flow_id.present? && flow.id == exclude_flow_id
          next if event_key.present? && event_already_fired?(flow, event_key)
          next unless flow.applies_to?(conversation)
          unless flow.trigger_matches?(message: message, conversation: conversation, deal: deal, label: label, status: status,
                                       lead_column_id: lead_column_id)
            next
          end

          run_variables = {}
          if message.present?
            run_variables['mensagem'] = message.content.to_s
            if message.incoming?
              run_variables['mensagem_recebida'] = message.content.to_s
              run_variables['last_reply'] = message.content.to_s
            else
              run_variables['mensagem_enviada'] = message.content.to_s
              run_variables['last_sent'] = message.content.to_s
            end
          end
          run_variables['etiqueta'] = label.to_s if label.present?
          run_variables.merge!(variables || {})
          run_variables['trigger_event_key'] = event_key if event_key.present?
          executor = ExecutorService.new(flow, conversation, deal: deal, variables: run_variables)
          # Varredura: filtrado por público/horário não grava run a
          # cada 5 minutos nem consome o evento; tenta de novo depois.
          next if retry_when_filtered && executor.filter_block.present?

          executor.start
        rescue StandardError => e
          Rails.logger.error("ConversationFlow #{flow.id} trigger #{trigger} failed: #{e.message}")
        end
      end
    end
  end
end
