module ConversationFlows
  # Varredura dos gatilhos por tempo, a cada 5 minutos pelo
  # TriggerSweepJob: cliente sem resposta (customer_no_reply), data
  # chegando (date_approaching) e agendamento próximo
  # (appointment_upcoming). Só fluxos ativos de cada tipo, candidatos
  # em lote limitado (BATCH por fluxo/varredura) e ordenados do mais
  # antigo para o mais novo; quem já disparou para o evento sai da
  # consulta (NOT EXISTS na chave de dedupe), então a fila anda mesmo
  # com backlog. Público/horário/atendente e as travas do motor (um
  # run ativo do fluxo na conversa, teto por hora) valem igual:
  # filtrado não consome o evento e a próxima varredura tenta de novo
  # enquanto ele ainda valer. Nunca levanta exceção para o job.
  class TriggerSweepService
    BATCH = 200

    def self.perform
      new.perform
    end

    def initialize(now: Time.current)
      @now = now
    end

    def perform
      sweep_customer_no_reply
      sweep_date_approaching
      sweep_appointment_upcoming
    end

    private

    # A tabela de fluxos é pequena (fluxos por conta); o índice
    # existente é (account_id, trigger_type, active).
    def each_flow(trigger)
      ConversationFlow.active.where(trigger_type: trigger).includes(:account).find_each do |flow|
        yield flow
      rescue StandardError => e
        Rails.logger.error("ConversationFlow #{flow.id} sweep #{trigger} failed: #{e.message}")
      end
    rescue StandardError => e
      Rails.logger.error("ConversationFlows sweep #{trigger} failed: #{e.message}")
    end

    # Exclui da consulta quem já tem run de verdade para o evento
    # (chave montada em SQL a partir do id da linha; só expressões
    # internas entram aqui, nunca texto do usuário).
    def without_fired_event(relation, flow, key_expression)
      relation.where(
        'NOT EXISTS (SELECT 1 FROM conversation_flow_runs sweep_runs ' \
        'WHERE sweep_runs.conversation_flow_id = ? ' \
        "AND sweep_runs.data->>'trigger_event_key' = #{key_expression})", flow.id
      )
    end

    def config_int(flow, key)
      value = flow.trigger_config&.dig(key)
      return nil if value.blank? || value.in?([true, false])

      Integer(value.to_s.strip, exception: false)
    end

    def truthy?(value)
      [true, 'true', 1, '1'].include?(value)
    end

    def account_zone(account)
      timezone = account.reporting_timezone.to_s
      timezone = 'America/Sao_Paulo' unless ActiveSupport::TimeZone[timezone].present?
      timezone
    end

    def format_time(account, time, format = '%d/%m/%Y %H:%M')
      return '' if time.blank?

      time.in_time_zone(account_zone(account)).strftime(format)
    end

    # trigger_config: { 'no_reply_minutes' => 30 } (obrigatório, > 0;
    # sem ele o fluxo não dispara). Conversa aberta cuja última
    # mensagem de verdade (incoming/outgoing/template, sem nota
    # privada nem atividade) é do cliente há pelo menos X minutos.
    # waiting_since entra como pré-filtro indexado (cliente esperando
    # desde então); a última mensagem confirma a definição — se o
    # cliente mandou outra mensagem agora há pouco, não dispara.
    def sweep_customer_no_reply
      each_flow('customer_no_reply') do |flow|
        minutes = config_int(flow, 'no_reply_minutes')
        next if minutes.nil? || minutes <= 0

        conversations = no_reply_candidates(flow, @now - minutes.minutes)
        messages = Message.where(id: conversations.map(&:trigger_message_id)).index_by(&:id)
        conversations.each do |conversation|
          message = messages[conversation.trigger_message_id]
          next if message.blank?

          TriggerService.event_trigger(
            'customer_no_reply', account: flow.account, conversation: conversation, message: message,
                                 event_key: "customer_no_reply:message:#{message.id}",
                                 variables: { 'sem_resposta_minutos' => ((@now - message.created_at) / 60).floor.to_s },
                                 retry_when_filtered: true, only_flow_id: flow.id
          )
        end
      end
    end

    def no_reply_candidates(flow, cutoff)
      relation = Conversation.where(account_id: flow.account_id, status: Conversation.statuses[:open])
                             .where('conversations.waiting_since <= ?', cutoff)
      relation = relation.where(inbox_id: flow.inbox_id) if flow.inbox_id.present?
      relation = relation.joins(
        'JOIN LATERAL (SELECT id, message_type, created_at FROM messages ' \
        'WHERE messages.conversation_id = conversations.id AND messages.private = false ' \
        'AND messages.message_type IN (0, 1, 3) ORDER BY messages.created_at DESC, messages.id DESC LIMIT 1) last_msg ON true'
      ).where('last_msg.message_type = 0 AND last_msg.created_at <= ?', cutoff)
      without_fired_event(relation, flow, "'customer_no_reply:message:' || last_msg.id::text")
        .order('last_msg.created_at ASC, conversations.id ASC')
        .limit(BATCH)
        .select('conversations.*, last_msg.id AS trigger_message_id')
        .to_a
    end

    # trigger_config: { 'date_field' => 'aniversario',
    # 'days_before' => 1, 'recurring' => true } — date_field
    # obrigatório (chave do custom_attributes do contato),
    # days_before padrão 0. Formatos aceitos no campo: YYYY-MM-DD
    # (aceita hora depois), DD/MM/YYYY e DD/MM. Sem ano é todo ano;
    # com ano é data única, salvo recurring=true (aniversário
    # guardado com o ano de nascimento). 29/02 em ano sem bissexto
    # cai em 28/02. A data é calculada no fuso da conta. Sem
    # conversa aberta registra e não envia. Não há índice em
    # custom_attributes: a consulta é limitada à conta (índice
    # account_id), ao valor da data e ao lote.
    def sweep_date_approaching
      each_flow('date_approaching') do |flow|
        field = flow.trigger_config&.dig('date_field').to_s.strip
        next if field.blank?

        raw_days = flow.trigger_config&.dig('days_before')
        days_before = raw_days.blank? ? 0 : config_int(flow, 'days_before')
        next if days_before.nil? || days_before.negative?

        target = @now.in_time_zone(account_zone(flow.account)).to_date + days_before.days
        recurring = truthy?(flow.trigger_config&.dig('recurring'))
        date_candidates(flow, field, target).each do |contact|
          occurrence = occurrence_on((contact.custom_attributes || {})[field], target, recurring: recurring)
          next if occurrence.blank?

          fire_date(flow, contact, field, occurrence, days_before)
        end
      end
    end

    def date_candidates(flow, field, target)
      iso = target.iso8601
      br = target.strftime('%d/%m/%Y')
      br_short = target.strftime('%d/%m')
      br_short_loose = "#{target.day}/#{target.month}"
      relation = Contact.where(account_id: flow.account_id).where(
        'btrim(custom_attributes->>?) IN (?) OR btrim(custom_attributes->>?) LIKE ? ' \
        'OR btrim(custom_attributes->>?) LIKE ? OR btrim(custom_attributes->>?) LIKE ? ' \
        'OR btrim(custom_attributes->>?) LIKE ?',
        field, [iso, br, br_short, br_short_loose], field, "#{iso}%", field, "%-#{target.strftime('%m-%d')}",
        field, "#{br_short}/%", field, "#{br_short_loose}/%"
      )
      without_fired_event(relation, flow, "'date_approaching:contact:' || contacts.id::text || ':#{iso}'")
        .order(:id).limit(BATCH).to_a
    end

    def fire_date(flow, contact, field, occurrence, days_before)
      variables = {
        'data.campo' => field, 'data.valor' => (contact.custom_attributes || {})[field].to_s,
        'data.quando' => occurrence.strftime('%d/%m/%Y'), 'data.dias_antes' => days_before.to_s,
        'data_evento' => occurrence.strftime('%d/%m/%Y')
      }
      event_key = "date_approaching:contact:#{contact.id}:#{occurrence.iso8601}"
      open_conversations = contact.conversations.where(status: :open)
      conversation = open_conversations
      conversation = conversation.where(inbox_id: flow.inbox_id) if flow.inbox_id.present?
      conversation = conversation.order(updated_at: :desc).first
      if conversation.blank?
        # Conversa aberta só em outra caixa: não consome o evento,
        # a próxima varredura tenta de novo se abrir na caixa certa.
        return if flow.inbox_id.present? && open_conversations.exists?

        TriggerService.record_without_conversation(
          flow, event_key: event_key, variables: variables,
                entry: "Não rodou: data #{variables['data.quando']} chegando, contato sem conversa aberta."
        )
        return
      end
      TriggerService.event_trigger('date_approaching', account: flow.account, conversation: conversation,
                                                       event_key: event_key, variables: variables,
                                                       retry_when_filtered: true, only_flow_id: flow.id)
    end

    # [dia, mês, ano ou nil] ou nil se o valor não é data aceita.
    def parse_date_value(value)
      text = value.to_s.strip
      if (match = text.match(/\A(\d{4})-(\d{2})-(\d{2})/))
        [match[3].to_i, match[2].to_i, match[1].to_i]
      elsif (match = text.match(%r{\A(\d{1,2})/(\d{1,2})/(\d{4})\z}))
        [match[1].to_i, match[2].to_i, match[3].to_i]
      elsif (match = text.match(%r{\A(\d{1,2})/(\d{1,2})\z}))
        [match[1].to_i, match[2].to_i, nil]
      end
    end

    def occurrence_on(value, target, recurring:)
      parsed = parse_date_value(value)
      return nil if parsed.blank?

      day, month, year = parsed
      if year.present? && !recurring
        date = safe_date(year, month, day)
        return date if date == target

        return nil
      end
      occurrence = safe_date(target.year, month, day)
      occurrence if occurrence == target
    end

    def safe_date(year, month, day)
      Date.new(year, month, day)
    rescue Date::Error
      Date.new(year, 2, 28) if month == 2 && day == 29
    end

    # trigger_config: { 'minutes_before' => 60 } (obrigatório, > 0).
    # Agendamento é o Event activity planejado (done_at vazio,
    # auto_done falso, scheduled_at marcado), ligado ao negócio e/ou
    # contato. Dispara quando faltam até X minutos e ainda não
    # começou; passou do horário, não manda atrasado. Negócio ganho
    # ou perdido não gera lembrete. Variáveis {{agendamento.*}}.
    def sweep_appointment_upcoming
      each_flow('appointment_upcoming') do |flow|
        minutes = config_int(flow, 'minutes_before')
        next if minutes.nil? || minutes <= 0

        appointment_candidates(flow, minutes).each do |event|
          next if event.deal.present? && !event.deal.open?

          fire_appointment(flow, event)
        end
      end
    end

    def appointment_candidates(flow, minutes)
      relation = Event.where(account_id: flow.account_id, kind: 'activity', done_at: nil, auto_done: false)
                      .where(scheduled_at: @now..(@now + minutes.minutes))
                      .includes(:contact)
      events = without_fired_event(relation, flow, "'appointment_upcoming:event:' || events.id::text")
               .order(:scheduled_at, :id).limit(BATCH).to_a
      deals = Deal.where(id: events.filter_map(&:deal_id)).includes(:conversation).index_by(&:id)
      events.each { |event| event.deal = deals[event.deal_id] if event.deal_id.present? }
      events
    end

    def fire_appointment(flow, event)
      variables = {
        'agendamento.titulo' => event.title.to_s, 'appointment.title' => event.title.to_s,
        'agendamento.quando' => format_time(flow.account, event.scheduled_at),
        'agendamento.data' => format_time(flow.account, event.scheduled_at, '%d/%m/%Y'),
        'agendamento.hora' => format_time(flow.account, event.scheduled_at, '%H:%M'),
        'agendamento.minutos' => [((event.scheduled_at - @now) / 60).ceil, 0].max.to_s,
        'tarefa.titulo' => event.title.to_s
      }
      event_key = "appointment_upcoming:event:#{event.id}"
      conversation = event.deal&.conversation || event.contact&.conversations&.order(:updated_at)&.last
      if conversation.blank?
        TriggerService.record_without_conversation(
          flow, event_key: event_key, variables: variables,
                entry: "Não rodou: agendamento \"#{event.title}\" próximo, contato sem conversa."
        )
        return
      end
      TriggerService.event_trigger('appointment_upcoming', account: flow.account, conversation: conversation,
                                                           deal: event.deal, event_key: event_key,
                                                           variables: variables, retry_when_filtered: true,
                                                           only_flow_id: flow.id)
    end
  end
end
