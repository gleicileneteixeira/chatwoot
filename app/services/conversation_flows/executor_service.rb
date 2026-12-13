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

    def initialize(flow, conversation, run: nil, deal: nil, variables: {})
      @flow = flow
      @conversation = conversation || deal&.conversation
      @run = run
      @deal = deal || run&.deal
      @variables = variables || {}
    end

    def start
      return if @flow.blank?
      return if @conversation.blank? && @deal.blank?
      return if depth >= MAX_DEPTH
      if @conversation.present? && ConversationFlowRun.active.exists?(conversation_flow: @flow, conversation: @conversation)
        return
      end
      if @conversation.present? &&
         ConversationFlowRun.where(conversation_flow: @flow, conversation: @conversation)
                            .where('created_at > ?', 1.hour.ago).count >= MAX_RUNS_PER_HOUR
        Rails.logger.warn("ConversationFlow #{@flow.id}: limite de execuções por hora atingido.")
        return
      end

      @run = ConversationFlowRun.create!(
        account: @flow.account,
        conversation_flow: @flow,
        conversation: @conversation,
        deal: @deal,
        status: 'active',
        data: @variables.merge('log' => [{ 'at' => Time.current.iso8601,
                                            'entry' => "Disparado: #{@flow.trigger_type}" }])
      )
      with_depth { walk(@flow.first_step) }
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
      if waiting_step&.block_type == 'capture_input'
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
        walk(step.next_after, depth + 1)
      when 'send_text'
        send_flow_text(step.config['text'].to_s)
        walk(step.next_after, depth + 1)
      when 'send_file'
        send_file(step)
        walk(step.next_after, depth + 1)
      when 'condition'
        walk(step.next_after(condition_matches?(step)), depth + 1)
      when 'switch'
        walk(switch_target(step), depth + 1)
      when 'delay'
        schedule_delay(step)
      when 'change_status'
        change_status(step)
        walk(step.next_after, depth + 1)
      when 'add_labels'
        add_labels(step)
        walk(step.next_after, depth + 1)
      when 'remove_labels'
        remove_labels(step)
        walk(step.next_after, depth + 1)
      when 'assign_agent'
        assign_agent(step)
        walk(step.next_after, depth + 1)
      when 'unassign_agent'
        @conversation.update!(assignee_id: nil, assignee_agent_bot_id: nil)
        walk(step.next_after, depth + 1)
      when 'assign_team'
        @conversation.update!(team_id: step.config['team_id'])
        walk(step.next_after, depth + 1)
      when 'unassign_team'
        @conversation.update!(team_id: nil)
        walk(step.next_after, depth + 1)
      when 'resolve_conversation'
        resolve_conversation
        walk(step.next_after, depth + 1)
      when 'reopen_conversation'
        @conversation.update!(status: :open)
        walk(step.next_after, depth + 1)
      when 'snooze_conversation'
        snooze_conversation(step)
        walk(step.next_after, depth + 1)
      when 'send_private_note'
        send_private_note(step)
        walk(step.next_after, depth + 1)
      when 'send_webhook'
        send_webhook(step)
        walk(step.next_after, depth + 1)
      when 'ai_agent'
        run_ai_agent(step)
        walk(step.next_after, depth + 1)
      when 'move_deal_stage'
        move_deal_stage(step)
        walk(step.next_after, depth + 1)
      when 'create_deal'
        create_deal(step)
        walk(step.next_after, depth + 1)
      when 'add_contact_labels'
        contact_labels(step, add: true)
        walk(step.next_after, depth + 1)
      when 'remove_contact_labels'
        contact_labels(step, add: false)
        walk(step.next_after, depth + 1)
      when 'notify_agent'
        notify_agent(step)
        walk(step.next_after, depth + 1)
      when 'send_audio'
        send_file(step)
        walk(step.next_after, depth + 1)
      when 'set_variable'
        field = step.config['field'].to_s.strip
        @run.data[field] = interpolate(step.config['value'].to_s) if field.present?
        @run.save!
        walk(step.next_after, depth + 1)
      when 'wait_reply', 'capture_input'
        @run.update!(status: 'waiting', current_step: step)
        schedule_wait_timeout(step)
      else
        walk(step.next_after, depth + 1)
      end
    rescue StandardError => e
      Rails.logger.error("ConversationFlow #{@flow.id} failed at step #{step&.id}: #{e.message}")
      finish_run('failed')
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
    end

    def send_file(step)
      return @run.log!('Enviar arquivo/áudio pulado: sem conversa.') if @conversation.blank?

      blob = ActiveStorage::Blob.find_signed(step.config['blob_signed_id'].to_s) if step.config['blob_signed_id'].present?
      return if blob.blank?

      params = {
        content: step.config['caption'].presence, private: false,
        attachments: [blob], content_attributes: { conversation_flow_id: @flow.id }
      }
      Messages::MessageBuilder.new(nil, @conversation, params).perform
    end

    def condition_matches?(step)
      text_matches?(@run.data['last_reply'].to_s, step.config['operator'], step.config['value'])
    end

    def text_matches?(reply, operator, value)
      reply = reply.to_s.downcase
      value = value.to_s.downcase
      return false if value.blank?

      case operator.to_s
      when 'equals' then reply == value
      when 'not_contains' then !reply.include?(value)
      else reply.include?(value)
      end
    end

    # Switch simples: casos por texto exato ou contém, na ordem;
    # o primeiro caso que bate leva para o bloco dele. Nenhum caso
    # bate → segue para o próximo bloco da ordem.
    def switch_target(step)
      reply = @run.data['last_reply'].to_s
      Array(step.config['cases']).each do |flow_case|
        next unless text_matches?(reply, flow_case['operator'], flow_case['value'])

        target = @flow.steps.find_by(id: flow_case['next_step_id'])
        return target if target.present?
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

    # Agente de IA: usa SEMPRE o Hub de IA do Chatwoot (AiHub::Router),
    # nunca chave direta de provedor. Sem chave configurada no Hub, o
    # bloco pula com aviso registrado e o fluxo segue — não quebra nada.
    def run_ai_agent(step)
      instruction = step.config['prompt'].to_s.strip
      return if instruction.blank?

      account = @conversation.account
      unless AiHub::Router.available?(account: account)
        Rails.logger.warn("ConversationFlow #{@flow.id}: Hub de IA sem chave — bloco Agente de IA pulado.")
        return
      end

      history = @conversation.messages.where(private: false).order(:created_at).last(10).map do |message|
        { role: message.incoming? ? 'user' : 'assistant', content: message.content.to_s }
      end
      messages = [
        { role: 'system', content: instruction },
        *history,
        { role: 'user', content: @run.data['last_reply'].to_s.presence || 'Responda ao cliente.' }
      ]
      result = AiHub::Router.chat(feature: 'conversation_flow', account: account, messages: messages)
      reply = result[:message].to_s.strip
      if reply.blank?
        Rails.logger.warn("ConversationFlow #{@flow.id}: Hub de IA sem resposta — bloco Agente de IA pulado.")
        return
      end

      send_flow_text(reply)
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
