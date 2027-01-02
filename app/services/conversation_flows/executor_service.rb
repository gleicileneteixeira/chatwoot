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
    # Delay de segurança anti-ban: mesmo sem bloco de delay manual, mensagens
    # do fluxo saem espaçadas em fila. Configurável por fluxo em
    # trigger_config['safety_delay_seconds'], nunca zero/perigoso (mín. 2s).
    DEFAULT_MESSAGE_DELAY = 3
    MIN_MESSAGE_DELAY = 2
    MAX_MESSAGE_DELAY = 60
    SEND_BLOCK_TYPES = %w[send_text send_file send_audio send_buttons send_list ai_agent].freeze
    # TikTok (DM/comentário pela ponte): texto acima de 150
    # caracteres é recusado pelo canal. O fluxo NUNCA corta calado:
    # trava com falha visível (log da execução + nota privada na
    # conversa) e não envia pedaço nenhum.
    TIKTOK_TEXT_LIMIT = 150

    # Falha visível de envio (ex.: texto acima do limite do
    # TikTok): encerra a execução como 'failed' com o motivo no
    # log, em vez de seguir como se tivesse enviado.
    class VisibleSendFailure < StandardError; end
    MAX_TIMEOUT_REMINDERS = 1
    # Travas anti-loop: profundidade de automações chamando automações
    # e teto de execuções do mesmo fluxo na mesma conversa por hora.
    MAX_DEPTH = 3
    MAX_RUNS_PER_HOUR = 20
    JSON_PATH_MISSING = Object.new.freeze
    # Teto da resposta do bloco http_request (não despeja arquivo
    # gigante na variável do run) e formato de email aceito na
    # captura validada e no bloco send_email.
    HTTP_RESPONSE_MAX_BYTES = 1_048_576
    # Métodos aceitos no bloco http_request e os que sempre levam o
    # corpo configurado (DELETE só leva se houver corpo; GET nunca).
    HTTP_METHODS = %w[GET POST PUT PATCH DELETE].freeze
    HTTP_BODY_METHODS = %w[POST PUT PATCH].freeze
    EMAIL_PATTERN = /\A[^@\s]+@[^@\s]+\.[^@\s]+\z/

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
      blocked = filter_block
      return blocked_run(blocked.last, blocked.first) if blocked.present?
      if @conversation.present? &&
         ConversationFlowRun.where(conversation_flow: @flow, conversation: @conversation)
                            .where("COALESCE(data->>'audience_filtered', 'false') <> 'true'")
                            .where("COALESCE(data->>'schedule_filtered', 'false') <> 'true'")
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

    # Filtro de público/horário como [flag, motivo] ou nil se pode
    # rodar. Público: a varredura dos gatilhos por tempo confere
    # antes de disparar para não gravar um run bloqueado a cada
    # 5 minutos — ela só tenta de novo na próxima varredura, até a
    # janela abrir ou o público bater (o evento não é consumido).
    def filter_block
      if (reason = audience_block_reason).present?
        ['audience_filtered', "filtro de público (#{reason})"]
      elsif (reason = schedule_block_reason).present?
        ['schedule_filtered', "fora da janela de horário (#{reason})"]
      end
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
    # Palavra-chave de saída (trigger_config['exit_keywords']): o
    # cliente pediu humano, então o bot encerra aqui, não executa os
    # próximos blocos e não volta — só um novo disparo cria outro run.
    def resume(reply_content)
      return unless @run&.waiting?
      return exit_to_human(reply_content.to_s) if exit_keyword_for(reply_content).present?

      waiting_step = @run.current_step
      validation_action, normalized_value = capture_validation(waiting_step, reply_content.to_s)
      return if validation_action == :retry

      @run.data['last_reply'] = reply_content.to_s
      @run.data['mensagem_recebida'] = reply_content.to_s
      if %w[capture_input send_buttons send_list].include?(waiting_step&.block_type)
        field = waiting_step.config['field'].presence || 'resposta'
        @run.data[field] = validation_action == :ok ? normalized_value : reply_content.to_s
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
          begin
            send_flow_text(step.config['timeout_message'].presence || default_timeout_message)
          rescue VisibleSendFailure
            return finish_run('failed')
          end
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
      return if pace_before_send(step)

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
      when 'read_json'
        read_json(step)
        advance(step, depth)
      when 'http_request'
        http_request(step)
        advance(step, depth)
      when 'ai_extract'
        ai_extract(step)
        advance(step, depth)
      when 'send_email'
        send_flow_email(step)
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
      if target.present? && SEND_BLOCK_TYPES.include?(step.block_type) &&
         (SEND_BLOCK_TYPES.include?(target.block_type) || target.block_type == 'delay')
        @run.data['pace_after_send'] = true
        @run.update!(status: 'waiting', current_step: target)
        ConversationFlows::ContinueJob.set(wait: safety_delay_seconds.seconds).perform_later(@run.id)
        return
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
      result = Macros::ExecutionService.new(macro, @conversation, user).perform
      case result
      when :scheduled
        @run.log!("Macro chamada: #{macro.name} (mensagens espaçadas em fila pelo delay de segurança da macro).")
      when :already_running
        @run.log!("Macro não duplicada: #{macro.name} já está rodando nesta conversa.")
      else
        @run.log!("Macro executada: #{macro.name}.")
      end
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

      guard_tiktok_text_limit!(text)

      params = {
        content: text, private: false,
        content_attributes: { conversation_flow_id: @flow.id }
      }
      Messages::MessageBuilder.new(nil, @conversation, params).perform
      mark_flow_send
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

        # Título só é cortado no limite do WhatsApp (20/24). Fora
        # dele vai texto numerado inteiro — e no TikTok o conjunto
        # ainda passa pela trava de 150, sem corte calado.
        { 'title' => whatsapp_conversation? ? title.truncate(kind == 'list' ? 24 : 20, omission: '') : title,
          'value' => (option.is_a?(Hash) ? option['value'].presence : nil) || title }
      end
      limit = kind == 'list' ? 10 : 3
      if options.length > limit
        @run.log!("#{kind == 'list' ? 'Lista' : 'Botões'}: só os primeiros #{limit} foram enviados (limite do WhatsApp).")
        options = options.first(limit)
      end
      text = interpolate(step.config['text'].to_s)
      return @run.log!('Botões/lista pulado: sem conversa ou sem opções.') if @conversation.blank? || options.empty?

      unless whatsapp_conversation?
        numbered = options.each_with_index.map { |option, index| "#{index + 1}. #{option['title']}" }.join("\n")
        @run.log!(tiktok_conversation? ? 'TikTok: botões/lista enviados como texto numerado (limite de 150 caracteres).'
                                       : 'Caixa não é WhatsApp: botões/lista enviados como texto numerado.')
        return send_flow_text([text.presence, numbered].compact.join("\n"))
      end

      params = {
        content: text.presence || 'Escolha uma opção:', private: false,
        content_type: 'input_select',
        content_attributes: { conversation_flow_id: @flow.id, interactive_type: kind, items: options }
      }
      Messages::MessageBuilder.new(nil, @conversation, params).perform
      mark_flow_send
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

      if tiktok_conversation?
        # Áudio/anexo na DM do TikTok não está provado na ponte:
        # tenta enviar, mas o aviso fica visível no log e na
        # conversa para ninguém achar que entregou sem prova.
        @run.log!('TikTok: áudio/anexo não confirmado neste canal; envio tentado, confira a entrega na conversa.')
        record_tiktok_media_warning(step)
        guard_tiktok_text_limit!(interpolate(step.config['caption'].to_s)) if step.config['caption'].present?
      end

      params = {
        content: step.config['caption'].presence, private: false,
        attachments: [blob], content_attributes: { conversation_flow_id: @flow.id }
      }
      Messages::MessageBuilder.new(nil, @conversation, params).perform
      mark_flow_send
      @run.save!
    end

    # Fontes da condição/switch (config['source'], padrão 'received'
    # para fluxos antigos): received|sent (mensagens), contact_name,
    # contact_phone, contact_email, contact_custom (config['field'] =
    # chave de custom_attributes), variable (config['field'] = nome da
    # variável do run) e hour (HH:MM no fuso da conta). Aliases da UI:
    # contact_custom_attribute = contact_custom, current_time = hour.
    def condition_source_text(config)
      contact = current_contact
      case config['source'].to_s
      when 'sent'
        @run.data['last_sent'].to_s.presence || @run.data['mensagem_enviada'].to_s
      when 'contact_name' then contact&.name.to_s
      when 'contact_phone' then contact&.phone_number.to_s
      when 'contact_email' then contact&.email.to_s
      when 'contact_custom', 'contact_custom_attribute'
        value = (contact&.custom_attributes || {})[config['field'].to_s]
        (value.is_a?(Hash) || value.is_a?(Array)) ? JSON.generate(value) : value.to_s
      when 'variable'
        value = @run.data[config['field'].to_s]
        (value.is_a?(Hash) || value.is_a?(Array)) ? JSON.generate(value) : value.to_s
      when 'hour', 'current_time' then account_now.strftime('%H:%M')
      else
        @run.data['last_reply'].to_s.presence || @run.data['mensagem_recebida'].to_s
      end
    end

    # Rótulo da fonte para o log, sem despejar o dado do contato:
    # só fonte/campo, operador e valor configurado (como já era).
    def condition_source_label(config)
      case config['source'].to_s
      when 'sent' then 'enviada'
      when 'contact_custom', 'contact_custom_attribute', 'variable' then "#{config['source']}:#{config['field']}"
      when 'contact_name', 'contact_phone', 'contact_email', 'hour', 'current_time' then config['source'].to_s
      else 'recebida'
      end
    end

    def condition_matches?(step)
      result = text_matches?(condition_source_text(step.config), step.config['operator'], step.config['value'])
      @run.log!("Condição (#{condition_source_label(step.config)} #{step.config['operator'].presence || 'contains'} " \
                "\"#{interpolate(step.config['value'].to_s).truncate(120)}\"): #{result ? 'sim' : 'não'}.")
      result
    end

    # Operadores: contains (padrão antigo), equals, not_equals,
    # starts_with, ends_with, not_contains, empty, not_empty,
    # greater_than, less_than, greater_or_equal, less_or_equal.
    # Aliases da UI: is_empty, is_not_empty, greater_than_or_equal,
    # less_than_or_equal. Texto sem diferenciar maiúsculas;
    # comparação numérica quando os dois lados são número (aceita
    # vírgula decimal) ou HH:MM — e, contra número puro, lê o número
    # inicial do texto (nota "5 - Excelente" >= 4). empty/not_empty
    # ignoram o valor; o valor passa por interpolate (ex.:
    # {{saudacao}}, {{hora}}, {{campo}}).
    OPERATOR_ALIASES = {
      'is_empty' => 'empty', 'is_not_empty' => 'not_empty',
      'greater_than_or_equal' => 'greater_or_equal',
      'less_than_or_equal' => 'less_or_equal'
    }.freeze
    NUMERIC_OPERATORS = %w[equals not_equals greater_than less_than greater_or_equal less_or_equal].freeze

    def normalize_operator(operator)
      OPERATOR_ALIASES[operator.to_s] || operator.to_s
    end

    def text_matches?(source_text, operator, value)
      operator = normalize_operator(operator)
      left = source_text.to_s.strip
      right = interpolate(value.to_s).strip
      case operator
      when 'empty' then return left.empty?
      when 'not_empty' then return !left.empty?
      end
      return false if right.empty?

      if NUMERIC_OPERATORS.include?(operator)
        pair = numeric_pair(left, right)
        return numeric_matches?(pair[0], operator, pair[1]) if pair.present?
      end

      left_text = left.downcase
      right_text = right.downcase
      case operator
      when 'equals' then left_text == right_text
      when 'not_equals' then left_text != right_text
      when 'starts_with' then left_text.start_with?(right_text)
      when 'ends_with' then left_text.end_with?(right_text)
      when 'not_contains' then !left_text.include?(right_text)
      when 'greater_than' then left_text > right_text
      when 'less_than' then left_text < right_text
      when 'greater_or_equal' then left_text >= right_text
      when 'less_or_equal' then left_text <= right_text
      else left_text.include?(right_text)
      end
    end

    def numeric_matches?(left, operator, right)
      case operator
      when 'equals' then left == right
      when 'not_equals' then left != right
      when 'greater_than' then left > right
      when 'less_than' then left < right
      when 'greater_or_equal' then left >= right
      when 'less_or_equal' then left <= right
      end
    end

    # Par numérico comparável: número puro ou HH:MM dos dois lados,
    # ou número/HH:MM inicial de um texto contra o outro lado puro.
    def numeric_pair(left, right)
      left_number = comparable_number(left)
      right_number = comparable_number(right)
      left_number = leading_comparable(left, right) if left_number.nil? && !right_number.nil?
      right_number = leading_comparable(right, left) if right_number.nil? && !left_number.nil?
      return nil if left_number.nil? || right_number.nil?

      [left_number, right_number]
    end

    def leading_comparable(text, other)
      if other.match?(/\A([01]?\d|2[0-3]):[0-5]\d\z/)
        match = text.match(/\A([01]?\d|2[0-3]):([0-5]\d)\b/)
        return match ? (match[1].to_i * 60) + match[2].to_i : nil
      end
      return nil unless other.match?(/\A-?\d+([.,]\d+)?\z/)

      match = text.match(/\A(-?\d+(?:[.,]\d+)?)\b/)
      match ? match[1].tr(',', '.').to_f : nil
    end

    # Número puro ou HH:MM (vira minutos) para comparar; senão nil.
    def comparable_number(text)
      if (match = text.match(/\A([01]?\d|2[0-3]):([0-5]\d)\z/))
        return (match[1].to_i * 60) + match[2].to_i
      end
      return text.tr(',', '.').to_f if text.match?(/\A-?\d+([.,]\d+)?\z/)

      nil
    end

    # Filtro de público (trigger_config['audience']): vale para
    # disparo automático, palavra-chave, webhook e regra de
    # automação; NÃO para chamada manual (disparo manual continua
    # rodando). Excluir vence; lista de inclusão não-vazia exige
    # bater. Telefone só dígitos, com/sem DDI 55; etiqueta olha
    # contato + conversa; custom_attribute olha o contato;
    # assignee_mode: any (padrão) | unassigned (só sem atendente) |
    # specific (só se conversation.assignee_id == assignee_id).
    # Devolve o motivo do bloqueio ou nil se pode rodar.
    def audience_block_reason
      return nil if manual_call?

      audience = @flow.trigger_config&.dig('audience')
      return nil unless audience.is_a?(Hash) && audience.present?

      contact = current_contact
      return 'conversa já tem atendente' if audience['assignee_mode'].to_s == 'unassigned' && @conversation&.assignee_id.present?
      if audience['assignee_mode'].to_s == 'specific' &&
         (audience['assignee_id'].blank? || @conversation&.assignee_id.to_i != audience['assignee_id'].to_i)
        return 'atendente fora do filtro'
      end
      return 'telefone na lista de exclusão' if phone_listed?(audience['exclude_phones'], contact)
      return 'etiqueta na lista de exclusão' if label_listed?(audience['exclude_labels'], contact)
      if Array(audience['include_phones']).reject { |phone| phone.to_s.strip.empty? }.any? &&
         !phone_listed?(audience['include_phones'], contact)
        return 'telefone fora da lista de inclusão'
      end
      if Array(audience['include_labels']).reject { |label| label.to_s.strip.empty? }.any? &&
         !label_listed?(audience['include_labels'], contact)
        return 'etiqueta fora da lista de inclusão'
      end

      custom_audience_block_reason(audience['custom_attribute'], contact)
    end

    def manual_call?
      @variables['disparo'].to_s == 'manual' || @variables[:disparo].to_s == 'manual' ||
        @trigger_label.to_s.start_with?('manual')
    end

    def phone_listed?(phones, contact)
      contact_digits = contact&.phone_number.to_s.gsub(/\D/, '')
      return false if contact_digits.empty?

      Array(phones).any? do |phone|
        digits = phone.to_s.gsub(/\D/, '')
        digits.present? &&
          (digits == contact_digits || digits == "55#{contact_digits}" || contact_digits == "55#{digits}")
      end
    end

    def label_listed?(labels, contact)
      wanted = Array(labels).map { |label| normalize_keyword_text(label) }.reject(&:blank?)
      return false if wanted.empty?

      present = (Array(contact&.label_list) + Array(@conversation&.label_list))
                .map { |label| normalize_keyword_text(label) }
      (wanted & present).any?
    end

    # custom_attribute: {key, mode: include|exclude (padrão include),
    # operator: equals|contains|empty|not_empty (aliases is_empty/
    # is_not_empty; padrão equals), value}. Include exige bater;
    # exclude bloqueia se bater.
    def custom_audience_block_reason(custom, contact)
      return nil unless custom.is_a?(Hash) && custom['key'].to_s.strip.present?

      actual = (contact&.custom_attributes || {})[custom['key'].to_s]
      actual = (actual.is_a?(Hash) || actual.is_a?(Array)) ? JSON.generate(actual) : actual.to_s
      operator = normalize_operator(custom['operator'].presence || 'equals')
      matched = text_matches?(actual, operator, custom['value'])
      if custom['mode'].to_s == 'exclude'
        return "atributo #{custom['key']} na exclusão" if matched
      elsif !matched
        return "atributo #{custom['key']} fora da inclusão"
      end
      nil
    end

    # Janela de horário (trigger_config['schedule']): {enabled,
    # start: 'HH:MM', end: 'HH:MM', days: [0=domingo..6=sábado],
    # vazio = todos}, no fuso da conta. Início inclui, fim exclui.
    # Janela que cruza a meia-noite (22:00-06:00) vale: à noite no
    # dia listado e na madrugada seguinte. start == end = dia todo
    # nos dias listados. Horário inválido = sem restrição (erro de
    # configuração não mata o fluxo). Fora da janela não dispara e
    # não agenda para a abertura — só registra. Manual roda sempre.
    def schedule_block_reason
      return nil if manual_call?

      schedule = @flow.trigger_config&.dig('schedule')
      return nil unless schedule.is_a?(Hash) && [true, 'true', 1, '1'].include?(schedule['enabled'])

      start_minutes = schedule_minutes(schedule['start'])
      end_minutes = schedule_minutes(schedule['end'])
      return nil if start_minutes.nil? || end_minutes.nil?
      return nil if within_schedule?(schedule, start_minutes, end_minutes)

      days = schedule_days(schedule)
      labels = %w[dom seg ter qua qui sex sáb]
      day_label = days.length == 7 ? 'todos os dias' : days.map { |day| labels[day] }.join(', ')
      "#{day_label} #{schedule['start']}–#{schedule['end']}"
    end

    def schedule_minutes(value)
      match = value.to_s.strip.match(/\A([01]?\d|2[0-3]):([0-5]\d)\z/)
      match ? (match[1].to_i * 60) + match[2].to_i : nil
    end

    def schedule_days(schedule)
      days = Array(schedule['days']).map { |day| day.to_i }.select { |day| (0..6).cover?(day) }.uniq
      days.empty? ? (0..6).to_a : days.sort
    end

    def within_schedule?(schedule, start_minutes, end_minutes)
      now = account_now
      minutes = (now.hour * 60) + now.min
      days = schedule_days(schedule)
      return days.include?(now.wday) if start_minutes == end_minutes

      if start_minutes < end_minutes
        days.include?(now.wday) && minutes >= start_minutes && minutes < end_minutes
      else
        (days.include?(now.wday) && minutes >= start_minutes) ||
          (days.include?((now.wday - 1) % 7) && minutes < end_minutes)
      end
    end

    # Bloqueado por público/horário: run encerrado (completed, status
    # existente) com log visível nas Execuções, sem enviar nada e sem
    # contar no limite de execuções por hora. A chave de dedupe do
    # evento (trigger_event_key) NÃO entra neste run: filtrado não
    # consome o evento — se a janela abrir, o mesmo evento ainda
    # pode disparar uma vez (a unicidade vale para o run de verdade).
    def blocked_run(reason, flag)
      ConversationFlowRun.create!(
        account: @flow.account,
        conversation_flow: @flow,
        conversation: @conversation,
        deal: @deal,
        status: 'completed',
        data: @variables.except('trigger_event_key', :trigger_event_key).merge(
          flag => true,
          'log' => [{ 'at' => Time.current.iso8601,
                      'entry' => "Não rodou: #{reason}." }]
        )
      )
    end

    # Bloco read_json: config['source_variable'] (variável do run com
    # JSON em texto ou hash), config['path'] (caminho simples tipo
    # cliente.nome, aceita índice numérico tipo itens.0.nome; vazio =
    # documento inteiro) e config['field'] (variável destino). Valor
    # salvo como texto; hash/array viram JSON. Caminho inexistente ou
    # JSON inválido = erro visível no log e o fluxo continua.
    def read_json(step)
      source = step.config['source_variable'].to_s.strip
      field = step.config['field'].to_s.strip
      path = step.config['path'].to_s.strip
      return @run.log!('Ler JSON: variável de origem ou destino não configurada.') if source.blank? || field.blank?

      raw = @run.data[source]
      return @run.log!("Ler JSON: variável {{#{source}}} não encontrada.") if raw.nil?

      parsed = raw.is_a?(String) ? JSON.parse(raw) : raw
      value = json_path_value(parsed, path)
      return @run.log!("Ler JSON: caminho \"#{path}\" não encontrado em {{#{source}}}.") if value.equal?(JSON_PATH_MISSING)

      @run.data[field] = (value.is_a?(Hash) || value.is_a?(Array)) ? JSON.generate(value) : value.to_s
      @run.save!
      @run.log!("Ler JSON: #{path.presence || '(documento inteiro)'} de {{#{source}}} salvo em {{#{field}}}.")
    rescue JSON::ParserError
      @run.log!("Ler JSON: {{#{source}}} não é um JSON válido.")
    rescue StandardError => e
      @run.log!("Ler JSON: erro ao ler {{#{source}}} (#{e.class}).")
    end

    def json_path_value(parsed, path)
      return parsed if path.blank?

      path.split('.').reduce(parsed) do |current, segment|
        case current
        when Hash
          return JSON_PATH_MISSING unless current.key?(segment)

          current[segment]
        when Array
          return JSON_PATH_MISSING unless segment.match?(/\A\d+\z/) && segment.to_i < current.length

          current[segment.to_i]
        else
          return JSON_PATH_MISSING
        end
      end
    end

    # Bloco http_request: config {method: 'GET'|'POST'|'PUT'|
    # 'PATCH'|'DELETE' (padrão GET), url, headers (opcional: texto
    # um por linha 'Nome: valor' — formato da UI — ou texto JSON;
    # valores aceitam variáveis), body (JSON/texto com variáveis:
    # vai no POST/PUT/PATCH e no DELETE se configurado; GET não
    # leva corpo), timeout_seconds
    # (padrão 10 sem config; UI manda 30, faixa 1–120 respeitada),
    # response_variable, mappings:
    # [{path, field}]}. Chama a API/banco pelo SafeFetch do projeto
    # (ssrf_filter: bloqueia rede privada/SSRF, tira headers
    # sensíveis em redirect para outro host), guarda o corpo bruto
    # em response_variable e cada mapping path (cliente.nome, mesmo
    # caminho do read_json) na variável field. Erro/timeout/HTTP
    # >= 400 = log visível com status/motivo e o fluxo continua,
    # nunca trava. Headers nunca vão para o log (nem a URL inteira,
    # que pode ter token na query: só método + host).
    def http_request(step)
      config = step.config
      method = config['method'].to_s.strip.upcase.presence || 'GET'
      unless HTTP_METHODS.include?(method)
        return @run.log!("Requisição HTTP: método \"#{method}\" não suportado " \
                         '(use GET, POST, PUT, PATCH ou DELETE); chamada não feita.')
      end

      url = interpolate(config['url'].to_s).strip
      return @run.log!('Requisição HTTP: URL não configurada; chamada não feita.') if url.blank?

      headers = parse_http_headers(config['headers'])
      if headers.nil?
        return @run.log!('Requisição HTTP: cabeçalhos (headers) inválidos (use uma linha "Nome: valor" por cabeçalho); ' \
                         'chamada não feita.')
      end

      timeout = config['timeout_seconds'].to_i
      timeout = 10 if timeout <= 0
      timeout = [timeout, 120].min
      host = http_host(url)
      body_text = nil
      SafeFetch.fetch(url, method: method.downcase.to_sym,
                      body: http_request_body(method, config['body']),
                      headers: headers.presence,
                      open_timeout: timeout, read_timeout: timeout,
                      max_bytes: HTTP_RESPONSE_MAX_BYTES, validate_content_type: false) do |result|
        result.tempfile.rewind
        body_text = result.tempfile.read.to_s.dup.force_encoding(Encoding::UTF_8).scrub
      end
      store_http_response(step, method, host, body_text.to_s)
    rescue SafeFetch::HttpError => e
      @run.log!("Requisição HTTP #{method} #{host}: servidor respondeu HTTP #{e.message.to_i}; fluxo continua.")
    rescue SafeFetch::FetchError => e
      @run.log!("Requisição HTTP #{method} #{host}: falhou (timeout/conexão: #{e.message.to_s.truncate(120)}); fluxo continua.")
    rescue SafeFetch::Error => e
      @run.log!("Requisição HTTP #{method} #{host}: URL inválida ou bloqueada (#{e.class.name.demodulize}); fluxo continua.")
    rescue StandardError => e
      @run.log!("Requisição HTTP #{method} #{host}: erro inesperado (#{e.class}); fluxo continua.")
    end

    def http_host(url)
      URI.parse(url).host.presence || '(host inválido)'
    rescue URI::InvalidURIError
      '(host inválido)'
    end

    # Corpo da chamada: POST/PUT/PATCH sempre levam o body
    # configurado (com variáveis interpoladas); DELETE só leva se
    # houver body configurado; GET nunca leva corpo.
    def http_request_body(method, raw_body)
      return nil if method == 'GET'

      body = interpolate(raw_body.to_s)
      return body if HTTP_BODY_METHODS.include?(method)

      body.presence
    end

    # Headers nos dois formatos: texto um por linha
    # "Authorization: Bearer {{token}}" (formato da UI) ou texto
    # JSON {"Authorization": "Bearer {{token}}"} (começando com {),
    # ou hash já montado. Valor passa por interpolate; formato
    # inválido devolve nil (quem chama loga e não faz a chamada).
    def parse_http_headers(raw)
      return {} if raw.blank?

      parsed = if raw.is_a?(Hash)
                 raw
               elsif raw.to_s.strip.start_with?('{')
                 JSON.parse(raw.to_s)
               else
                 parse_http_header_lines(raw.to_s)
               end
      return nil unless parsed.is_a?(Hash)

      parsed.transform_keys { |key| key.to_s.strip }.transform_values { |value| interpolate(value.to_s.strip) }
    rescue JSON::ParserError
      nil
    end

    def parse_http_header_lines(text)
      headers = {}
      text.each_line do |line|
        next if line.strip.blank?

        name, separator, value = line.partition(':')
        return nil if separator.blank? || name.strip.blank?

        headers[name.strip] = value.strip
      end
      headers
    end

    def store_http_response(step, method, host, body_text)
      response_variable = step.config['response_variable'].to_s.strip
      @run.data[response_variable] = body_text if response_variable.present?
      apply_http_mappings(step, body_text)
      @run.save!
      saved = response_variable.present? ? " resposta salva em {{#{response_variable}}}." : ''
      @run.log!("Requisição HTTP #{method} #{host}: ok;#{saved}")
    end

    def apply_http_mappings(step, body_text)
      mappings = Array(step.config['mappings']).select { |mapping| mapping.is_a?(Hash) }
      return if mappings.empty?

      parsed = begin
        JSON.parse(body_text)
      rescue JSON::ParserError
        JSON_PATH_MISSING
      end
      return @run.log!('Requisição HTTP: resposta não é JSON; mapeamentos não aplicados.') if parsed.equal?(JSON_PATH_MISSING)

      mappings.each do |mapping|
        path = mapping['path'].to_s.strip
        field = mapping['field'].to_s.strip
        next if field.blank?

        value = json_path_value(parsed, path)
        if value.equal?(JSON_PATH_MISSING)
          @run.log!("Requisição HTTP: caminho \"#{path}\" não encontrado na resposta.")
        else
          @run.data[field] = (value.is_a?(Hash) || value.is_a?(Array)) ? JSON.generate(value) : value.to_s
        end
      end
    end

    # Bloco ai_extract: config {instruction, field}. A IA do Hub
    # (AiHub::Router, nunca chave direta) extrai o dado da última
    # resposta do cliente (ex.: CPF/nome/valor de um texto livre),
    # respondendo JSON {value, confidence}; value vai para a
    # variável field e o log mostra a confiança (nunca o valor, que
    # pode ser dado sensível). Sem Hub/erro/JSON inválido/dado não
    # encontrado = log visível, campo não gravado, fluxo continua.
    def ai_extract(step)
      instruction = step.config['instruction'].to_s.strip
      field = step.config['field'].to_s.strip
      return @run.log!('Extrair com IA: instrução ou campo não configurado.') if instruction.blank? || field.blank?

      source = @run.data['last_reply'].to_s.presence || @run.data['mensagem_recebida'].to_s
      return @run.log!('Extrair com IA: sem resposta do cliente para extrair.') if source.blank?
      unless AiHub::Router.available?(account: @flow.account)
        return @run.log!('Extrair com IA pulado: Hub de IA sem chave configurada; campo não gravado.')
      end

      messages = [
        { role: 'system',
          content: "Extraia o dado pedido do texto do cliente. Instrução: #{interpolate(instruction)}\n" \
                   'Responda SOMENTE com JSON válido no formato {"value": <dado ou null>, "confidence": <0 a 1>}. ' \
                   'Se o dado não estiver no texto, use "value": null. Não invente.' },
        { role: 'user', content: source.truncate(4000) }
      ]
      result = AiHub::Router.chat(feature: 'conversation_flow', account: @flow.account, messages: messages) || {}
      reply = result[:message].to_s.strip
      if reply.blank?
        error_label = result[:error_code] ? " (erro #{result[:error_code]})" : ''
        return @run.log!("Extrair com IA: Hub sem resposta#{error_label}; campo não gravado, fluxo continua.")
      end

      parsed = parse_ai_json(reply)
      return @run.log!('Extrair com IA: resposta da IA não é JSON válido; campo não gravado, fluxo continua.') if parsed.nil?

      value = parsed['value']
      if value.nil? || (value.is_a?(String) && value.strip.blank?)
        return @run.log!('Extrair com IA: dado não encontrado no texto; campo não gravado, fluxo continua.')
      end

      @run.data[field] = (value.is_a?(Hash) || value.is_a?(Array)) ? JSON.generate(value) : value.to_s
      @run.save!
      confidence = parsed['confidence']
      confidence_label = confidence.is_a?(Numeric) ? " (confiança #{format('%.2f', confidence)})" : ''
      @run.log!("Extrair com IA: dado salvo em {{#{field}}}#{confidence_label}.")
    rescue StandardError => e
      @run.log!("Extrair com IA: erro (#{e.class}); campo não gravado, fluxo continua.")
    end

    def parse_ai_json(reply)
      text = reply.sub(/\A```(?:json)?\s*/i, '').sub(/\s*```\z/, '')
      parsed = JSON.parse(text[/\{.*\}/m] || text)
      parsed.is_a?(Hash) ? parsed : nil
    rescue JSON::ParserError
      nil
    end

    # Bloco send_email: config {to, subject, body}, todos com
    # variáveis interpoladas; to aceita vários emails separados por
    # vírgula/ponto e vírgula. Usa o ConversationFlowMailer (padrão
    # ActionMailer do projeto, remetente da instalação) com
    # deliver_later para não travar o fluxo no SMTP. Destinatário
    # inválido/corpo vazio/SMTP não configurado/erro ao enfileirar
    # = log visível e o fluxo continua.
    def send_flow_email(step)
      recipients = interpolate(step.config['to'].to_s).split(/[;,]/).map(&:strip).reject(&:blank?)
      subject = interpolate(step.config['subject'].to_s).strip.presence || "Mensagem do fluxo #{@flow.name}"
      body = interpolate(step.config['body'].to_s)
      if recipients.empty? || recipients.any? { |email| !email.match?(EMAIL_PATTERN) }
        return @run.log!('Enviar email: destinatário não configurado ou inválido; email não enviado, fluxo continua.')
      end
      return @run.log!('Enviar email: corpo vazio; email não enviado, fluxo continua.') if body.strip.blank?
      unless ENV.fetch('SMTP_ADDRESS', nil).present? || Rails.env.development?
        return @run.log!('Enviar email: SMTP não configurado nesta instalação; email não enviado, fluxo continua.')
      end

      ConversationFlowMailer.with(account: @flow.account)
                            .flow_email(to: recipients, subject: subject, body: body)
                            .deliver_later
      @run.log!("Email enfileirado para #{recipients.join(', ')} (assunto: #{subject.truncate(80)}).")
    rescue StandardError => e
      @run.log!("Enviar email: erro ao enfileirar (#{e.class}); fluxo continua.")
    end

    # Captura validada (capture_input e, pelo mesmo caminho,
    # send_buttons/send_list): config {validation_type:
    # 'none'|'phone'|'email'|'number'|'date', validation_message,
    # max_attempts (padrão 3)}. Resposta inválida: envia a
    # validation_message (ou a padrão pt-BR), continua esperando e
    # conta a tentativa no run (data['validation_attempts_<step>']);
    # ao atingir max_attempts, segue o fluxo com a última resposta
    # e log visível. Válida: guarda o valor normalizado no campo.
    # Devolve [:retry], [:ok, valor] ou [:none] (sem validação).
    def capture_validation(step, reply)
      return [:none] unless %w[capture_input send_buttons send_list].include?(step&.block_type)

      type = step.config['validation_type'].to_s
      return [:none] if type.blank? || type == 'none'

      valid, normalized = validate_capture_value(type, reply)
      attempts_key = "validation_attempts_#{step.id}"
      if valid
        @run.data.delete(attempts_key)
        return [:ok, normalized]
      end

      attempts = (@run.data[attempts_key] || 0).to_i + 1
      max_attempts = step.config['max_attempts'].to_i
      max_attempts = 3 if max_attempts <= 0
      @run.data['last_reply'] = reply
      @run.data['mensagem_recebida'] = reply
      if attempts >= max_attempts
        @run.data.delete(attempts_key)
        @run.save!
        @run.log!("Validação (#{type}): #{attempts} resposta(s) inválida(s), limite atingido; " \
                  'fluxo segue com a última resposta.')
        return [:ok, reply]
      end

      @run.data[attempts_key] = attempts
      @run.save!
      @run.log!("Validação (#{type}): resposta inválida (tentativa #{attempts} de #{max_attempts}); aguardando nova resposta.")
      send_flow_text(step.config['validation_message'].presence || default_validation_message(type))
      [:retry]
    end

    # [válido?, valor normalizado]. Telefone BR: 10/11 dígitos com
    # DDD (aceita +55 e máscara), celular de 11 dígitos começa com
    # 9; guarda +55DDDnumero. Email: formato, guarda minúsculo.
    # Número: aceita vírgula decimal e milhar com ponto
    # (1.234,56), guarda com ponto decimal. Data: DD/MM/AAAA ou
    # AAAA-MM-DD de verdade (31/02 não passa), guarda AAAA-MM-DD.
    # Tipo desconhecido não trava o cliente: aceita como veio.
    def validate_capture_value(type, reply)
      text = reply.to_s.strip
      case type
      when 'phone'
        digits = text.gsub(/\D/, '')
        digits = digits[2..] if [12, 13].include?(digits.length) && digits.start_with?('55')
        valid = digits.match?(/\A[1-9]\d(?:9\d{8}|\d{8})\z/)
        [valid, valid ? "+55#{digits}" : nil]
      when 'email'
        email = text.downcase
        [email.match?(EMAIL_PATTERN), email]
      when 'number'
        normalized = normalize_capture_number(text)
        [normalized.present?, normalized]
      when 'date'
        date = parse_capture_date(text)
        [date.present?, date&.iso8601]
      else
        [true, reply.to_s]
      end
    end

    def normalize_capture_number(text)
      cleaned = text.gsub(/\s/, '')
      return cleaned.delete('.').tr(',', '.') if cleaned.match?(/\A-?\d{1,3}(\.\d{3})+(,\d+)?\z/)
      return cleaned.tr(',', '.') if cleaned.match?(/\A-?\d+([.,]\d+)?\z/)

      nil
    end

    def parse_capture_date(text)
      if text.match?(%r{\A\d{2}/\d{2}/\d{4}\z})
        Date.strptime(text, '%d/%m/%Y')
      elsif text.match?(/\A\d{4}-\d{2}-\d{2}\z/)
        Date.strptime(text, '%Y-%m-%d')
      end
    rescue ArgumentError
      nil
    end

    def default_validation_message(type)
      case type
      when 'phone' then 'Esse telefone não parece válido. Pode enviar com DDD? Exemplo: (11) 99999-9999.'
      when 'email' then 'Esse email não parece válido. Pode conferir e enviar de novo? Exemplo: nome@email.com.'
      when 'number' then 'Preciso de um número válido. Pode enviar só o número? Exemplo: 1500 ou 1500,50.'
      when 'date' then 'Essa data não parece válida. Pode enviar no formato DD/MM/AAAA? Exemplo: 25/12/2026.'
      else 'Não entendi. Pode enviar de novo?'
      end
    end

    # Palavra-chave de saída geral do fluxo: lista em
    # trigger_config['exit_keywords'] (aceita texto separado por
    # vírgula), sem diferenciar maiúsculas nem acento.
    def exit_keyword_for(content)
      keywords = @flow.trigger_config&.dig('exit_keywords')
      keywords = keywords.to_s.split(',') if keywords.is_a?(String)
      normalized = normalize_keyword_text(content)
      Array(keywords).map { |keyword| keyword.to_s.strip }.reject(&:blank?)
                     .find { |keyword| normalized.include?(normalize_keyword_text(keyword)) }
    end

    def normalize_keyword_text(text)
      ActiveSupport::Inflector.transliterate(text.to_s).downcase.strip
    end

    # Cliente pediu humano: encerra o run (bot não volta), atribui
    # atendente/time se configurado em
    # trigger_config['exit_assign_agent_id'/'exit_assign_team_id'] e
    # deixa nota privada + log visível. O stop_keyword do bloco
    # ai_agent continua valendo dentro daquele bloco.
    def exit_to_human(reply_content)
      keyword = exit_keyword_for(reply_content)
      @run.data['last_reply'] = reply_content
      @run.data['mensagem_recebida'] = reply_content
      @run.data['exit_keyword'] = keyword
      @run.data['human_handoff'] = true
      @run.save!
      assign_exit_human
      @run.log!("Palavra de saída \"#{keyword}\": bot encerrado e humano chamado. Próximos blocos não executam.")
      notify_human_handoff(keyword)
      finish_run
    end

    def assign_exit_human
      return if @conversation.blank?

      config = @flow.trigger_config || {}
      agent = @flow.account.users.find_by(id: config['exit_assign_agent_id']) if config['exit_assign_agent_id'].present?
      if agent.present?
        Conversations::AssignmentService.new(conversation: @conversation, assignee_id: agent.id).perform
        @run.log!("Atendimento humano atribuído a #{agent.name}.")
      end
      team = @flow.account.teams.find_by(id: config['exit_assign_team_id']) if config['exit_assign_team_id'].present?
      return if team.blank?

      @conversation.update!(team_id: team.id)
      @run.log!("Atendimento humano atribuído ao time #{team.name}.")
    end

    def notify_human_handoff(keyword)
      return if @conversation.blank?

      Messages::MessageBuilder.new(
        nil, @conversation,
        { content: "Fluxo \"#{@flow.name}\" encerrado: o cliente pediu atendimento humano " \
                   "(palavra de saída \"#{keyword}\"). O bot não volta nesta conversa; humano assume.",
          private: true, content_attributes: { conversation_flow_id: @flow.id } }
      ).perform
    rescue StandardError => e
      Rails.logger.error("ConversationFlow #{@flow.id} handoff note failed: #{e.message}")
    end

    def tiktok_conversation?
      inbox = @conversation&.inbox
      inbox.present? && (inbox.tiktok? || inbox.tiktok_lite?)
    end

    def whatsapp_conversation?
      @conversation&.inbox&.whatsapp?
    end

    # Trava dos 150 do TikTok: acima do limite NÃO envia, NÃO
    # corta — registra no log, deixa nota privada visível na
    # conversa e encerra a execução como falha com o motivo.
    def guard_tiktok_text_limit!(text)
      return unless tiktok_conversation?
      return if text.to_s.length <= TIKTOK_TEXT_LIMIT

      message = "TikTok: texto com #{text.to_s.length} caracteres passou do limite de #{TIKTOK_TEXT_LIMIT}; " \
                'nada foi enviado e nada foi cortado. Encurte o texto do bloco e chame o fluxo de novo.'
      @run.log!(message)
      record_visible_failure_note(message)
      raise VisibleSendFailure, message
    end

    def record_tiktok_media_warning(step)
      kind = step.block_type == 'send_audio' ? 'Áudio' : 'Arquivo/anexo'
      record_visible_failure_note(
        "Fluxo \"#{@flow.name}\": #{kind} enviado numa conversa TikTok — entrega de áudio/anexo neste canal " \
        'ainda não está confirmada. Confira se a pessoa recebeu antes de confiar neste bloco.'
      )
    end

    def record_visible_failure_note(content)
      return if @conversation.blank?

      Messages::MessageBuilder.new(
        nil, @conversation,
        { content: content, private: true, content_attributes: { conversation_flow_id: @flow.id } }
      ).perform
    rescue StandardError => e
      Rails.logger.error("ConversationFlow #{@flow.id} visible failure note failed: #{e.message}")
    end

    def safety_delay_seconds
      raw = @flow.trigger_config&.dig('safety_delay_seconds')
      seconds = raw.to_i
      seconds = DEFAULT_MESSAGE_DELAY if raw.blank? || seconds <= 0
      seconds.clamp(MIN_MESSAGE_DELAY, MAX_MESSAGE_DELAY)
    end

    # Fila espaçada: se a última mensagem do fluxo saiu há menos que o delay
    # de segurança, espera o restante antes de enviar a próxima — mesmo com
    # blocos de ação/condição no meio. Delay manual soma: ele já esperou por
    # cima do pace do advance, então aqui o relógio já passou.
    def pace_before_send(step)
      return false unless SEND_BLOCK_TYPES.include?(step.block_type)

      last = @run.data['last_flow_send_at'].to_f
      elapsed = Time.current.to_f - last
      if last.positive? && elapsed < safety_delay_seconds
        wait = (safety_delay_seconds - elapsed).ceil
        @run.update!(status: 'waiting', current_step: step)
        ConversationFlows::ContinueJob.set(wait: wait.seconds).perform_later(@run.id)
        return true
      end
      false
    end

    # Relógio do pace: marca quando a mensagem REALMENTE saiu (depois do
    # envio), não quando o bloco começou — bloco de IA demora gerando e
    # marcar antes deixava a próxima mensagem sair colada na resposta.
    def mark_flow_send
      @run.data['last_flow_send_at'] = Time.current.to_f
    end

    def schedule_delay(step)
      # Delay do nó é EXTRA: o pace de segurança já foi esperado no advance.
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

    # Horário da conta: reporting_timezone válido, senão
    # America/Sao_Paulo. Base de {{saudacao}}, {{hora}} e da fonte
    # 'hour' da condição.
    def account_now
      timezone = @flow.account.reporting_timezone.to_s
      timezone = 'America/Sao_Paulo' unless ActiveSupport::TimeZone[timezone].present?
      Time.current.in_time_zone(timezone)
    end

    # 05:00–11:59 Bom dia, 12:00–17:59 Boa tarde, resto Boa noite.
    def greeting(hour = account_now.hour)
      case hour
      when 5..11 then 'Bom dia'
      when 12..17 then 'Boa tarde'
      else 'Boa noite'
      end
    end

    # Variáveis reutilizáveis: contato, agente, negócio, etiqueta,
    # mensagem que disparou e qualquer campo capturado/definido
    # ({{campo}}), em português e inglês. Automáticas:
    # {{saudacao}}/{{greeting}} e {{hora}}/{{time}} (HH:MM), que
    # vencem variável capturada com o mesmo nome.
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
      now = account_now
      values['saudacao'] = greeting(now.hour)
      values['greeting'] = values['saudacao']
      values['hora'] = now.strftime('%H:%M')
      values['time'] = values['hora']
      text.to_s.gsub(/\{\{\s*([\w.]+)\s*\}\}/) { values[Regexp.last_match(1)].to_s }
    end
  end
end
