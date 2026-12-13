module ConversationFlows
  # Motor de execução do construtor de fluxos (parte 1).
  # Anda pelos blocos em ordem, envia mensagens na conversa, PAUSA
  # quando o fluxo espera uma resposta do cliente e só continua
  # quando a resposta chega — nunca segue sozinho. Um erro num bloco
  # nunca quebra a conversa: o run termina como 'failed' e a
  # conversa segue normal. Cada bloco de ação reutiliza o
  # endpoint/serviço que o Chatwoot já tem para aquela ação.
  class ExecutorService
    MAX_STEPS = 100
    MAX_TIMEOUT_REMINDERS = 1
    # Travas anti-loop: profundidade de automações chamando automações
    # e teto de execuções do mesmo fluxo na mesma conversa por hora.
    MAX_DEPTH = 3
    MAX_RUNS_PER_HOUR = 20

    # Por que o start não disparou (already_running, rate_limited,
    # depth, no_conversation) — quem chama na mão mostra o erro.
    attr_reader :blocked_reason

    def initialize(flow, conversation, run: nil, deal: nil, variables: {}, trigger_label: nil)
      @flow = flow
      @conversation = conversation || deal&.conversation
      @run = run
      @deal = deal || run&.deal
      @variables = variables || {}
      @trigger_label = trigger_label
    end

    def start
      return block('no_conversation') if @flow.blank? || (@conversation.blank? && @deal.blank?)
      return block('depth') if depth >= MAX_DEPTH
      if @conversation.present? && ConversationFlowRun.active.exists?(conversation_flow: @flow, conversation: @conversation)
        return block('already_running')
      end
      if @conversation.present? &&
         ConversationFlowRun.where(conversation_flow: @flow, conversation: @conversation)
                            .where('created_at > ?', 1.hour.ago).count >= MAX_RUNS_PER_HOUR
        Rails.logger.warn("ConversationFlow #{@flow.id}: limite de execuções por hora atingido.")
        return block('rate_limited')
      end

      @run = ConversationFlowRun.create!(
        account: @flow.account,
        conversation_flow: @flow,
        conversation: @conversation,
        deal: @deal,
        status: 'active',
        data: @variables.merge('log' => [{ 'at' => Time.current.iso8601,
                                            'entry' => "Disparado: #{@trigger_label.presence || @flow.trigger_type}" }])
      )
      with_depth { walk(@flow.first_step) }
      @run.reload
    end

    def block(reason)
      @blocked_reason = reason
      nil
    end

    def depth
      Thread.current[:conversation_flow_depth] || 0
    end

    def with_depth
      Thread.current[:conversation_flow_depth] = depth + 1
      yield
    ensure
      Thread.current[:conversation_flow_depth] = depth - 1
    end

    # Retoma um run parado em Aguardar Resposta / Capturar Input.
    def resume(reply_content)
      return unless @run&.waiting?

      waiting_step = @run.current_step
      @run.data['last_reply'] = reply_content.to_s
      @run.data['mensagem_recebida'] = reply_content.to_s
      if %w[capture_input send_buttons send_list].include?(waiting_step&.block_type)
        field = waiting_step.config['field'].presence || 'resposta'
        @run.data[field] = reply_content.to_s
      end
      @run.update!(status: 'active')
      @run.log!("Resposta recebida: #{reply_content.to_s.truncate(120)}")
      with_depth { walk(waiting_step&.next_after) }
    end

    # Retoma um run parado num Delay (chamado pelo job agendado).
    def continue
      return unless @run&.waiting?

      @run.update!(status: 'active')
      with_depth { walk(@run.current_step) }
    end

    # O tempo de espera pela resposta acabou (chamado pelo job agendado).
    # O que acontece é configurável no bloco: mandar lembrete, encerrar
    # a conversa ou ir para outro bloco.
    def handle_timeout(step_id)
      return unless @run&.waiting?
      return unless @run.current_step_id == step_id

      step = @run.current_step
      case step.config['timeout_action'].to_s
      when 'reminder'
        if (@run.data['timeout_reminders_sent'] || 0) < MAX_TIMEOUT_REMINDERS
          send_flow_text(step.config['timeout_message'].presence || default_timeout_message)
          @run.data['timeout_reminders_sent'] = (@run.data['timeout_reminders_sent'] || 0) + 1
          @run.save!
          schedule_wait_timeout(step)
        else
          resolve_conversation
          finish_run
        end
      when 'go_to_step'
        target = @flow.steps.find_by(id: step.config['timeout_next_step_id'])
        if target.present?
          @run.update!(status: 'active')
          walk(target)
        else
          resolve_conversation
          finish_run
        end
      else # 'resolve' (padrão) ou qualquer outro valor
        resolve_conversation
        finish_run
      end
    end

    private

    def walk(step, depth = 0)
      return finish_run if step.blank?
      return finish_run('failed') if depth >= MAX_STEPS

      @run.update!(current_step: step)
      @run.log!("Bloco #{step.position}: #{step.block_type}")
      case step.block_type
      when 'start'
        advance(step, depth)
      when 'send_text'
        send_flow_text(step.config['text'].to_s)
        advance(step, depth)
      when 'send_file'
        send_file(step)
        advance(step, depth)
      when 'condition'
        advance(step, depth, condition_matches?(step))
      when 'switch'
        walk(switch_target(step), depth + 1)
      when 'delay'
        schedule_delay(step)
      when 'change_status'
        change_status(step)
        advance(step, depth)
      when 'add_labels'
        add_labels(step)
        advance(step, depth)
      when 'remove_labels'
        remove_labels(step)
        advance(step, depth)
      when 'assign_agent'
        assign_agent(step)
        advance(step, depth)
      when 'unassign_agent'
        @conversation.update!(assignee_id: nil, assignee_agent_bot_id: nil)
        advance(step, depth)
      when 'assign_team'
        @conversation.update!(team_id: step.config['team_id'])
        advance(step, depth)
      when 'unassign_team'
        @conversation.update!(team_id: nil)
        advance(step, depth)
      when 'resolve_conversation'
        resolve_conversation
        advance(step, depth)
      when 'reopen_conversation'
        @conversation.update!(status: :open)
        advance(step, depth)
      when 'snooze_conversation'
        snooze_conversation(step)
        advance(step, depth)
      when 'send_private_note'
        send_private_note(step)
        advance(step, depth)
      when 'send_webhook'
        send_webhook(step)
        advance(step, depth)
      when 'ai_agent'
        run_ai_agent(step)
        advance(step, depth)
      when 'move_deal_stage'
        move_deal_stage(step)
        advance(step, depth)
      when 'create_deal'
        create_deal(step)
        advance(step, depth)
      when 'add_contact_labels'
        contact_labels(step, add: true)
        advance(step, depth)
      when 'remove_contact_labels'
        contact_labels(step, add: false)
        advance(step, depth)
      when 'notify_agent'
        notify_agent(step)
        advance(step, depth)
      when 'send_audio'
        send_file(step)
        advance(step, depth)
      when 'set_variable'
        field = step.config['field'].to_s.strip
        @run.data[field] = interpolate(step.config['value'].to_s) if field.present?
        @run.save!
        advance(step, depth)
      when 'send_buttons', 'send_list'
        send_interactive(step)
        if step.config['wait_reply'] == false
          advance(step, depth)
        else
          @run.update!(status: 'waiting', current_step: step)
          schedule_wait_timeout(step)
        end
      when 'move_lead_column'
        move_lead_column(step)
        advance(step, depth)
      when 'remove_lead_column'
        @conversation&.update!(lead_column_id: nil)
        @run.log!('Lead tirado da coluna personalizada.')
        advance(step, depth)
      when 'win_deal'
        deal = current_deal
        if deal.present?
          deal.mark_as_won!
          @run.log!("Negócio ganho: #{deal.name}.")
        else
          @run.log!('Ganhar negócio: nenhum negócio ligado.')
        end
        advance(step, depth)
      when 'lose_deal'
        deal = current_deal
        if deal.present?
          deal.mark_as_lost!(interpolate(step.config['lost_reason'].to_s))
          @run.log!("Negócio perdido: #{deal.name}.")
        else
          @run.log!('Perder negócio: nenhum negócio ligado.')
        end
        advance(step, depth)
      when 'create_deal_task'
        create_deal_task(step)
        advance(step, depth)
      when 'add_deal_participant'
        add_deal_participant(step)
        advance(step, depth)
      when 'assign_deal_agent'
        deal = current_deal
        user = @flow.account.users.find_by(id: step.config['agent_id'])
        if deal.present? && user.present?
          deal.update!(assignee_id: user.id)
          @run.log!("Responsável do negócio: #{user.name}.")
        else
          @run.log!('Responsável do negócio: negócio ou atendente não encontrado.')
        end
        advance(step, depth)
      when 'set_deal_priority'
        deal = current_deal
        priority = step.config['priority'].to_s
        if deal.present? && Deal.priority_levels.key?(priority)
          deal.update!(priority_level: priority)
          @run.log!("Prioridade do negócio: #{priority}.")
        else
          @run.log!('Prioridade do negócio: negócio ou prioridade inválida.')
        end
        advance(step, depth)
      when 'apply_sla'
        apply_sla(step)
        advance(step, depth)
      when 'set_conversation_priority'
        priority = step.config['priority'].to_s
        if @conversation.present? && Conversation.priorities.key?(priority)
          @conversation.update!(priority: priority)
          @run.log!("Prioridade da conversa: #{priority}.")
        end
        advance(step, depth)
      when 'run_macro'
        run_macro(step)
        advance(step, depth)
      when 'wait_reply', 'capture_input'
        @run.update!(status: 'waiting', current_step: step)
        schedule_wait_timeout(step)
      else
        advance(step, depth)
      end
    rescue StandardError => e
      Rails.logger.error("ConversationFlow #{@flow.id} failed at step #{step&.id}: #{e.message}")
      finish_run('failed')
    end

    # Avança para o próximo bloco respeitando a linhazinha manual;
    # o caminho fica registrado no log das Execuções.
    def advance(step, depth, condition_result = nil)
      target = step.next_after(condition_result)
      if target.blank?
        @run.log!("Bloco #{step.position} sem próximo: fluxo termina aqui.")
      elsif step.manual_link?(condition_result)
        @run.log!("Ligação manual: bloco #{step.position} -> bloco #{target.position} (#{target.block_type}).")
      end
      walk(target, depth + 1)
    end

    def finish_run(status = 'completed')
      return if @run.blank? || @run.status == status && @run.current_step_id.nil?

      @run.log!(status == 'failed' ? 'Execução falhou (ver log acima).' : 'Execução concluída.')
      @run.finish!(status)
    rescue StandardError
      @run&.finish!(status)
    end

    def current_deal
      @deal ||= @run&.deal
      @deal ||= @conversation&.deals&.order(:updated_at)&.last if @conversation.respond_to?(:deals)
      @deal ||= @conversation&.contact&.deals&.open&.order(:updated_at)&.last
      @deal
    end

    def current_contact
      @conversation&.contact || current_deal&.contact
    end

    # Mover o card: etapa escolhida (pode ser de outro funil) ou
    # próxima etapa do funil atual ("mensagem X -> próxima etapa").
    def move_deal_stage(step)
      deal = current_deal
      return @run.log!('Mover card: nenhum negócio ligado à conversa.') if deal.blank?

      stage = if step.config['next_stage']
                deal.pipeline.stages.ordered.where('position > ?', deal.stage.position).first
              else
                @flow.account.stages.find_by(id: step.config['stage_id'])
              end
      return @run.log!('Mover card: etapa não encontrada.') if stage.blank?

      deal.update!(stage_id: stage.id, pipeline_id: stage.pipeline_id)
      @deal = deal
      @run.update!(deal: deal)
      @run.log!("Card movido para #{stage.name} (#{stage.pipeline.name}).")
    end

    def create_deal(step)
      contact = current_contact
      return @run.log!('Criar negócio: sem contato.') if contact.blank?

      pipeline = @flow.account.pipelines.find_by(id: step.config['pipeline_id']) || @flow.account.pipelines.ordered.first
      return @run.log!('Criar negócio: nenhum funil existe.') if pipeline.blank?

      stage = pipeline.stages.find_by(id: step.config['stage_id']) || pipeline.stages.ordered.first
      existing = contact.deals.open.where(pipeline: pipeline).order(:updated_at).last
      if existing.present? && step.config['avoid_duplicate'] != false
        @deal = existing
        @run.update!(deal: existing)
        return @run.log!("Negócio aberto já existia e foi reaproveitado: #{existing.name}.")
      end

      deal = @flow.account.deals.create!(
        pipeline: pipeline, stage: stage, contact: contact, conversation: @conversation,
        name: interpolate(step.config['name'].presence || '{{contato.nome}}'),
        amount_in_cents: (step.config['amount'].to_f * 100).round,
        assignee_id: step.config['assignee_id'].presence || @conversation&.assignee_id
      )
      @deal = deal
      @run.update!(deal: deal)
      @run.log!("Negócio criado: #{deal.name} em #{stage.name}.")
    end

    # Mover o lead no quadro: coluna fixa muda o status e limpa a
    # marca; coluna personalizada só marca, status não muda.
    def move_lead_column(step)
      return @run.log!('Mover lead: sem conversa.') if @conversation.blank?

      column = step.config['column'].to_s
      if column.start_with?('custom:')
        lead_column = @flow.account.lead_columns.find_by(id: column.delete_prefix('custom:'))
        return @run.log!('Mover lead: coluna não encontrada.') if lead_column.blank?

        @conversation.update!(lead_column_id: lead_column.id)
        @run.log!("Lead movido para a coluna #{lead_column.name}.")
      elsif LeadColumn::FIXED_KEYS.include?(column)
        @conversation.update!(status: column, lead_column_id: nil)
        @run.log!("Lead movido para a coluna #{column}.")
      else
        @run.log!('Mover lead: coluna não configurada.')
      end
    end

    def create_deal_task(step)
      deal = current_deal
      return @run.log!('Criar tarefa: nenhum negócio ligado.') if deal.blank?

      title = interpolate(step.config['title'].to_s).presence || 'Retornar contato'
      hours = step.config['due_in_hours'].to_i
      hours = 24 if hours <= 0
      event = deal.events.create!(
        account: @flow.account, contact: deal.contact, kind: 'activity',
        title: title, scheduled_at: hours.hours.from_now, schedule_type: 'reminder'
      )
      @run.log!("Tarefa criada no negócio: #{event.title} (vence em #{hours}h).")
    end

    def add_deal_participant(step)
      deal = current_deal
      user = @flow.account.users.find_by(id: step.config['agent_id'])
      return @run.log!('Participante: negócio ou atendente não encontrado.') if deal.blank? || user.blank?
      return @run.log!('Participante: já é o responsável principal.') if deal.assignee_id == user.id

      deal.deal_participants.find_or_create_by!(user: user)
      @run.log!("Participante adicionado ao negócio: #{user.name}.")
    end

    # SLA: política aplicável da conta (enterprise). Sem política ou
    # conversa não aplicável, pula com registro — nunca quebra.
    def apply_sla(step)
      return @run.log!('SLA: sem conversa.') if @conversation.blank?
      return @run.log!('SLA: conversa já tem SLA aplicado.') if @conversation.sla_policy_id.present?
      unless @flow.account.respond_to?(:sla_policies)
        return @run.log!('SLA: políticas de SLA indisponíveis nesta instalação.')
      end

      policy = @flow.account.sla_policies.find_by(id: step.config['sla_policy_id'])
      return @run.log!('SLA: política não encontrada.') if policy.blank?
      if @conversation.respond_to?(:sla_applicable?) && !@conversation.sla_applicable?
        return @run.log!('SLA: conversa não é aplicável a SLA.')
      end

      @conversation.update!(sla_policy_id: policy.id)
      @run.log!("SLA aplicado: #{policy.name}.")
    end

    # Chamar uma macro existente da conta, pelo mesmo serviço que o
    # botão de macro usa.
    def run_macro(step)
      return @run.log!('Macro: sem conversa.') if @conversation.blank?

      macro = @flow.account.macros.find_by(id: step.config['macro_id'])
      return @run.log!('Macro: não encontrada.') if macro.blank?

      user = @conversation.assignee || @flow.account.users.first
      Macros::ExecutionService.new(macro, @conversation, user).perform
      @run.log!("Macro executada: #{macro.name}.")
    end

    def contact_labels(step, add:)
      contact = current_contact
      labels = Array(step.config['labels']).map(&:to_s).reject(&:blank?)
      return if contact.blank? || labels.empty?

      if add
        contact.add_labels(labels)
      else
        contact.update!(label_list: contact.label_list - labels)
      end
      @run.log!("Etiquetas do contato #{add ? 'adicionadas' : 'removidas'}: #{labels.join(', ')}.")
    end

    def notify_agent(step)
      user = @flow.account.users.find_by(id: step.config['agent_id']) || @conversation&.assignee || current_deal&.assignee
      return @run.log!('Notificar: nenhum atendente.') if user.blank?
      return @run.log!('Notificar: sem conversa para ancorar o aviso.') if @conversation.blank?

      NotificationBuilder.new(
        notification_type: 'conversation_mention', user: user,
        account: @flow.account, primary_actor: @conversation
      ).perform
      text = interpolate(step.config['message'].to_s)
      if text.present?
        Messages::MessageBuilder.new(nil, @conversation,
                                     { content: text, private: true,
                                       content_attributes: { conversation_flow_id: @flow.id } }).perform
      end
      @run.log!("Atendente notificado: #{user.name}.")
    end

    def send_flow_text(text)
      text = interpolate(text.to_s)
      return if text.blank?
      return @run.log!('Enviar texto pulado: sem conversa.') if @conversation.blank?

      params = {
        content: text, private: false,
        content_attributes: { conversation_flow_id: @flow.id }
      }
      Messages::MessageBuilder.new(nil, @conversation, params).perform
      @run.data['last_sent'] = text
      @run.data['mensagem_enviada'] = text
      @run.save!
    end

    # Botões (até 3) e lista (até 10) do WhatsApp, pelo mesmo
    # input_select que o canal já sabe enviar (nuvem, Unoapi e
    # 360dialog). Em caixa que não é WhatsApp, vai texto numerado
    # de reserva e o log registra — nunca some em silêncio.
    def send_interactive(step)
      kind = step.block_type == 'send_list' ? 'list' : 'button'
      options = Array(step.config['options']).filter_map do |option|
        title = interpolate(option.is_a?(Hash) ? option['title'].to_s : option.to_s).strip
        next if title.blank?

        { 'title' => title.truncate(kind == 'list' ? 24 : 20, omission: ''),
          'value' => (option.is_a?(Hash) ? option['value'].presence : nil) || title }
      end
      limit = kind == 'list' ? 10 : 3
      if options.length > limit
        @run.log!("#{kind == 'list' ? 'Lista' : 'Botões'}: só os primeiros #{limit} foram enviados (limite do WhatsApp).")
        options = options.first(limit)
      end
      text = interpolate(step.config['text'].to_s)
      return @run.log!('Botões/lista pulado: sem conversa ou sem opções.') if @conversation.blank? || options.empty?

      unless @conversation.inbox.whatsapp?
        numbered = options.each_with_index.map { |option, index| "#{index + 1}. #{option['title']}" }.join("\n")
        @run.log!('Caixa não é WhatsApp: botões/lista enviados como texto numerado.')
        return send_flow_text([text.presence, numbered].compact.join("\n"))
      end

      params = {
        content: text.presence || 'Escolha uma opção:', private: false,
        content_type: 'input_select',
        content_attributes: { conversation_flow_id: @flow.id, interactive_type: kind, items: options }
      }
      Messages::MessageBuilder.new(nil, @conversation, params).perform
      @run.data['last_sent'] = params[:content]
      @run.save!
      @run.log!("#{kind == 'list' ? 'Lista' : 'Botões'} enviados no WhatsApp: #{options.map { |o| o['title'] }.join(' | ')}.")
    end

    def send_file(step)
      return @run.log!('Enviar arquivo/áudio pulado: sem conversa.') if @conversation.blank?

      blob = nil
      if step.config['flow_media_id'].present?
        media = @flow.account.flow_media.find_by(id: step.config['flow_media_id'])
        blob = media&.file&.blob
        @run.log!("Mídia da biblioteca: #{media.name}.") if media.present?
      end
      blob ||= ActiveStorage::Blob.find_signed(step.config['blob_signed_id'].to_s) if step.config['blob_signed_id'].present?
      return @run.log!('Enviar arquivo/áudio pulado: nenhum arquivo escolhido.') if blob.blank?

      params = {
        content: step.config['caption'].presence, private: false,
        attachments: [blob], content_attributes: { conversation_flow_id: @flow.id }
      }
      Messages::MessageBuilder.new(nil, @conversation, params).perform
    end

    # Fonte da condição: mensagem recebida do cliente (padrão) ou
    # última mensagem enviada, como nas condições do Typebot.
    def condition_source_text(config)
      if config['source'].to_s == 'sent'
        @run.data['last_sent'].to_s.presence || @run.data['mensagem_enviada'].to_s
      else
        @run.data['last_reply'].to_s.presence || @run.data['mensagem_recebida'].to_s
      end
    end

    def condition_matches?(step)
      result = text_matches?(condition_source_text(step.config), step.config['operator'], step.config['value'])
      @run.log!("Condição (#{step.config['source'] == 'sent' ? 'enviada' : 'recebida'} #{step.config['operator']} " \
                "\"#{step.config['value']}\"): #{result ? 'sim' : 'não'}.")
      result
    end

    def text_matches?(reply, operator, value)
      reply = reply.to_s.strip.downcase
      value = value.to_s.strip.downcase
      return false if value.blank?

      case operator.to_s
      when 'equals' then reply == value
      when 'starts_with' then reply.start_with?(value)
      when 'ends_with' then reply.end_with?(value)
      when 'not_contains' then !reply.include?(value)
      else reply.include?(value)
      end
    end

    # Switch: casos com as mesmas condições de texto, na ordem; o
    # primeiro que bate leva para o bloco ligado nele. Caso com a
    # linhazinha apagada (no_next) termina o fluxo. Nenhum caso
    # bate → próximo pela ligação manual ou pela ordem.
    def switch_target(step)
      reply = condition_source_text(step.config)
      Array(step.config['cases']).each_with_index do |flow_case, index|
        next unless text_matches?(reply, flow_case['operator'], flow_case['value'])

        target = @flow.steps.find_by(id: flow_case['next_step_id'])
        if target.present?
          @run.log!("Switch caso #{index + 1} bateu: ligação manual -> bloco #{target.position} (#{target.block_type}).")
          return target
        end
        return nil if flow_case['no_next']

        return step.next_after
      end
      step.next_after
    end

    def schedule_delay(step)
      seconds = step.config['seconds'].to_i
      seconds = 0 if seconds.negative?
      next_step = step.next_after
      @run.update!(status: 'waiting', current_step: next_step)
      ConversationFlows::ContinueJob.set(wait: seconds.seconds).perform_later(@run.id)
    end

    # Tempo de espera pela resposta, configurável no bloco.
    # Sem tempo configurado, espera para sempre até a resposta chegar.
    def schedule_wait_timeout(step)
      minutes = step.config['timeout_minutes'].to_i
      return if minutes <= 0

      ConversationFlows::WaitTimeoutJob.set(wait: minutes.minutes).perform_later(@run.id, step.id)
    end

    def default_timeout_message
      'Ainda estou aqui! Posso ajudar em mais alguma coisa?'
    end

    def change_status(step)
      status = step.config['status'].to_s
      return unless Conversation.statuses.key?(status)

      @conversation.update!(status: status)
    end

    def resolve_conversation
      @conversation&.update!(status: :resolved)
    end

    def snooze_conversation(step)
      hours = step.config['hours'].to_i
      hours = 24 if hours <= 0
      @conversation.update!(status: :snoozed, snoozed_until: hours.hours.from_now)
    end

    def add_labels(step)
      labels = Array(step.config['labels']).map(&:to_s).reject(&:blank?)
      @conversation.add_labels(labels) if labels.any?
    end

    def remove_labels(step)
      labels = Array(step.config['labels']).map(&:to_s).reject(&:blank?)
      return if labels.empty?

      @conversation.update!(label_list: @conversation.label_list - labels)
    end

    def assign_agent(step)
      return if step.config['agent_id'].blank?

      Conversations::AssignmentService.new(
        conversation: @conversation, assignee_id: step.config['agent_id']
      ).perform
    end

    def send_private_note(step)
      text = interpolate(step.config['text'].to_s)
      return if text.blank?

      params = {
        content: text, private: true,
        content_attributes: { conversation_flow_id: @flow.id }
      }
      Messages::MessageBuilder.new(nil, @conversation, params).perform
    end

    # Envio para fora: reutiliza o WebhookJob do Chatwoot (o mesmo
    # usado pelas automações), com o conteúdo da conversa e do contato.
    def send_webhook(step)
      url = step.config['url'].to_s.strip
      return if url.blank?

      payload = @conversation.webhook_data.merge(
        event: 'conversation_flow.webhook',
        flow_id: @flow.id,
        flow_name: @flow.name,
        contact: {
          name: @conversation.contact&.name,
          email: @conversation.contact&.email,
          phone_number: @conversation.contact&.phone_number
        },
        last_reply: @run.data['last_reply'],
        captured: @run.data.except('last_reply')
      )
      WebhookJob.perform_later(url, payload)
    end

    # Agente de IA do fluxo (como no print do Astra): nome, instrução,
    # limites claros do que ele faz e onde não atende, modelo opcional
    # e regra de parada/transferência. Usa SEMPRE o Hub de IA do
    # Chatwoot (AiHub::Router), nunca chave direta de provedor. Sem
    # chave no Hub, pula com registro e o fluxo segue.
    def run_ai_agent(step)
      config = step.config
      instruction = config['prompt'].to_s.strip
      return @run.log!('Agente de IA: sem instrução configurada.') if instruction.blank?

      deal = current_deal
      if config['exclude_stage_id'].present? && deal&.stage_id.to_i == config['exclude_stage_id'].to_i
        return @run.log!("Agente de IA não atende nesta fase (#{deal.stage.name}): pulado.")
      end
      if config['exclude_lead_column_id'].present? &&
         @conversation&.lead_column_id.to_i == config['exclude_lead_column_id'].to_i
        return @run.log!('Agente de IA não atende nesta coluna do Leads: pulado.')
      end

      reply_text = @run.data['last_reply'].to_s
      stop_keyword = config['stop_keyword'].to_s.strip.downcase
      if stop_keyword.present? && reply_text.downcase.include?(stop_keyword)
        transfer_from_ai(step)
        return @run.log!("Agente de IA parou pela palavra de parada (#{stop_keyword}) e transferiu.")
      end

      account = @conversation.account
      unless AiHub::Router.available?(account: account)
        return @run.log!('Agente de IA pulado: Hub de IA sem chave configurada.')
      end

      system = []
      system << "Você é #{config['agent_name'].presence || 'o assistente virtual'}."
      system << instruction
      system << "Limites (o que você NÃO faz): #{config['limits']}" if config['limits'].present?
      if config['transfer_agent_id'].present? || config['transfer_team_id'].present?
        system << 'Se o cliente pedir um atendente humano ou o assunto sair dos seus limites, ' \
                  'responda apenas que vai transferir para um atendente e não tente resolver.'
      end
      history = @conversation.messages.where(private: false).order(:created_at).last(10).map do |message|
        { role: message.incoming? ? 'user' : 'assistant', content: message.content.to_s }
      end
      messages = [
        { role: 'system', content: system.join("\n") },
        *history,
        { role: 'user', content: reply_text.presence || 'Responda ao cliente.' }
      ]
      result = AiHub::Router.chat(feature: 'conversation_flow', account: account, messages: messages,
                                  preferred_model: config['model'].presence)
      reply = result[:message].to_s.strip
      return @run.log!('Agente de IA pulado: Hub sem resposta.') if reply.blank?

      send_flow_text(reply)
      @run.log!("Agente de IA respondeu#{result[:model] ? " (#{result[:model]})" : ''}.")
    end

    def transfer_from_ai(step)
      config = step.config
      if config['transfer_agent_id'].present?
        Conversations::AssignmentService.new(
          conversation: @conversation, assignee_id: config['transfer_agent_id']
        ).perform
      end
      @conversation.update!(team_id: config['transfer_team_id']) if config['transfer_team_id'].present?
    end

    # Variáveis reutilizáveis: contato, agente, negócio, etiqueta,
    # mensagem que disparou e qualquer campo capturado/definido
    # ({{campo}}), em português e inglês.
    def interpolate(text)
      contact = current_contact
      deal = current_deal
      values = {
        'contato.nome' => contact&.name, 'contact.name' => contact&.name,
        'contato.telefone' => contact&.phone_number, 'contact.phone' => contact&.phone_number,
        'contato.email' => contact&.email, 'contact.email' => contact&.email,
        'agente.nome' => @conversation&.assignee&.name, 'agent.name' => @conversation&.assignee&.name,
        'negocio.nome' => deal&.name, 'deal.name' => deal&.name,
        'negocio.valor' => deal ? format('%.2f', deal.amount_in_cents / 100.0) : nil,
        'deal.value' => deal ? format('%.2f', deal.amount_in_cents / 100.0) : nil,
        'etapa' => deal&.stage&.name, 'stage' => deal&.stage&.name,
        'funil' => deal&.pipeline&.name, 'pipeline' => deal&.pipeline&.name
      }
      (@run&.data || {}).each { |key, value| values[key.to_s] = value if value.is_a?(String) }
      text.to_s.gsub(/\{\{\s*([\w.]+)\s*\}\}/) { values[Regexp.last_match(1)].to_s }
    end
  end
end
