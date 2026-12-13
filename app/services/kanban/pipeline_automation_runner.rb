# frozen_string_literal: true

require 'net/http'
require 'uri'

module Kanban
  # Avalia as regras de automação de um funil para um evento de um negócio
  # e executa as ações das regras que batem (gatilho + condições).
  # Nunca levanta exceção: uma regra ruim não pode quebrar a ação do
  # usuário (mover o card, salvar o negócio) nem o job de hora em hora.
  # Cada ação é executada dentro do seu próprio rescue; se uma falhar
  # (ex.: webhook fora do ar), as outras continuam e o card move mesmo
  # assim. Cada execução é registrada no histórico do negócio.
  class PipelineAutomationRunner
    # Trava contra recursão: as ações (mover, mudar status) disparam os
    # callbacks do negócio de novo; dentro de uma execução, o runner não
    # reavalia as regras.
    def self.running?
      Thread.current[:kanban_automation_running] == true
    end

    def self.with_running_guard
      Thread.current[:kanban_automation_running] = true
      yield
    ensure
      Thread.current[:kanban_automation_running] = false
    end

    def initialize(deal:, trigger:, context: {})
      @deal = deal
      @trigger = trigger.to_s
      @context = context.with_indifferent_access
    end

    def perform
      return false if self.class.running?
      return false unless @deal&.persisted?

      self.class.with_running_guard do
        matching_rules.each { |rule| run_rule(rule) }
      end
      true
    rescue StandardError => e
      ChatwootExceptionTracker.new(e, account: @deal.account).capture_exception
      false
    end

    private

    def matching_rules
      rules = @deal.pipeline&.pipeline_automations&.enabled&.to_a || []
      rules.select do |rule|
        rule.trigger == @trigger && trigger_matches?(rule) &&
          Kanban::DealConditionMatcher.matches_all?(@deal, rule.conditions)
      end
    end

    # O gatilho pode ter um filtro próprio (ex.: mover para a etapa X,
    # status virou ganho, campo valor mudou, parado há N dias).
    def trigger_matches?(rule)
      config = rule.trigger_config || {}
      case @trigger
      when 'deal_moved_to_stage'
        config['stage_id'].blank? || config['stage_id'].to_i == @context[:stage_id].to_i
      when 'deal_status_changed'
        config['status'].blank? || config['status'].to_s == @context[:status].to_s
      when 'field_changed'
        config['field'].blank? || config['field'].to_s == @context[:field].to_s
      when 'deal_stalled'
        days = (config['days'] || 0).to_i
        days.positive? && Kanban::DealConditionMatcher.stalled_days(@deal) >= days
      else
        true
      end
    end

    def run_rule(rule)
      dedup_key = @context[:dedup_key]
      if dedup_key.present?
        begin
          PipelineAutomationRun.create!(
            pipeline_automation: rule, deal: @deal, dedup_key: dedup_key
          )
        rescue ActiveRecord::RecordNotUnique, ActiveRecord::RecordInvalid
          # Já executou para este fato (ex.: esta tarefa vencida): não repete.
          return false
        end
      end

      executed = []
      Array(rule.actions).each do |action|
        result = run_action(action)
        executed << describe_action(action, result)
      end
      record_run(rule, executed)
      true
    rescue StandardError => e
      ChatwootExceptionTracker.new(e, account: @deal.account).capture_exception
      record_run(rule, ["Erro: #{e.message.to_s.truncate(200)}"])
      false
    end

    def run_action(action)
      action = action.with_indifferent_access if action.is_a?(Hash)
      return 'ação inválida' unless action.is_a?(Hash)

      case action[:type].to_s
      when 'move_to_stage' then move_to_stage(action)
      when 'change_status' then change_status(action)
      when 'update_field' then update_field(action)
      when 'send_message' then send_message(action)
      when 'call_webhook' then call_webhook(action)
      when 'create_task' then create_task(action)
      when 'notify_assignee' then notify_assignee
      else 'ação desconhecida'
      end
    rescue StandardError => e
      ChatwootExceptionTracker.new(e, account: @deal.account).capture_exception
      "erro: #{e.message.to_s.truncate(200)}"
    end

    def move_to_stage(action)
      stage = @deal.account.stages.find_by(id: action[:stage_id])
      return 'etapa não encontrada' if stage.blank?

      @deal.update!(stage_id: stage.id, pipeline_id: stage.pipeline_id)
      "movido para #{stage.name}"
    end

    def change_status(action)
      status = action[:status].to_s
      return 'status inválido' unless %w[open won lost].include?(status)

      case status
      when 'won' then @deal.mark_as_won!
      when 'lost' then @deal.mark_as_lost!(action[:lost_reason].to_s)
      else @deal.update!(status: :open)
      end
      "status: #{status}"
    end

    def update_field(action)
      field = action[:field].to_s
      value = action[:value]
      case field
      when 'priority_level'
        return 'prioridade inválida' unless %w[none low medium high].include?(value.to_s)

        @deal.update!(priority_level: value)
        "prioridade: #{value}"
      when 'amount_in_cents'
        cents = (value.to_f * 100).round
        return 'valor inválido' if cents.negative?

        @deal.update!(amount_in_cents: cents)
        "valor atualizado"
      when 'assignee_id'
        assignee = value.to_s == 'none' ? nil : @deal.account.users.find_by(id: value)
        return 'responsável não encontrado' if value.to_s != 'none' && assignee.blank?

        @deal.update!(assignee: assignee)
        "responsável: #{assignee&.name || 'nenhum'}"
      else
        update_custom_field(field, value)
      end
    end

    def update_custom_field(field, value)
      definition_id = field.to_s.sub('custom_field_', '')
      definition = @deal.pipeline&.deal_custom_field_definitions&.find_by(id: definition_id)
      return 'campo personalizado não encontrado' if definition.blank?

      attributes = @deal.custom_attributes.merge(definition_id => value)
      @deal.update!(custom_attributes: attributes)
      "campo #{definition.name} atualizado"
    end

    def send_message(action)
      message = action[:message].to_s
      if action[:ai_prompt].present?
        generated = generate_message_with_ai(action[:ai_prompt].to_s)
        return generated if generated.start_with?('IA indisponível', 'erro:')

        message = generated
      end
      return 'mensagem vazia' if message.blank?

      sender = Kanban::StageAutomationSender.new(@deal)
      title = I18n.t('deals.history.notification_automation', default: 'Automation message sent')
      sent = sender.send_automation_message(message, title: title)
      sent ? 'mensagem enviada' : 'mensagem não enviada (sem conversa)'
    end

    # Geração do texto pelo Hub de IA do Chatwoot (AiHub::Router): nunca
    # chama provedor direto. Sem Hub disponível, devolve o aviso e a ação
    # não envia nada — não manda o prompt cru para o contato.
    def generate_message_with_ai(prompt)
      rendered_prompt = Kanban::StageMessageRenderer.render(prompt, @deal)
      result = AiHub::Router.chat(
        feature: 'editor', account: @deal.account,
        messages: [
          { role: 'system', content: 'Você escreve mensagens curtas e diretas para clientes no WhatsApp, em português, sem emojis excessivos.' },
          { role: 'user', content: rendered_prompt }
        ],
        max_output_tokens: 300
      )
      return result[:message].to_s.strip if result[:message].present?

      "IA indisponível: #{result[:error] || 'sem modelo'}"
    rescue StandardError => e
      ChatwootExceptionTracker.new(e, account: @deal.account).capture_exception
      "erro: #{e.message.to_s.truncate(200)}"
    end

    def call_webhook(action)
      url = action[:url].to_s.strip
      return 'URL vazia' if url.blank?

      uri = URI.parse(url)
      return 'URL inválida' unless uri.is_a?(URI::HTTP)

      http = Net::HTTP.new(uri.host, uri.port)
      http.use_ssl = uri.scheme == 'https'
      http.open_timeout = 5
      http.read_timeout = 10
      request = Net::HTTP::Post.new(uri.request_uri, 'Content-Type' => 'application/json')
      request.body = webhook_payload.to_json
      response = http.request(request)
      "webhook: HTTP #{response.code}"
    rescue StandardError => e
      "webhook falhou: #{e.message.to_s.truncate(200)}"
    end

    def webhook_payload
      {
        event: @trigger,
        deal: {
          id: @deal.id, name: @deal.name, status: @deal.status,
          stage_id: @deal.stage_id, stage: @deal.stage&.name,
          pipeline_id: @deal.pipeline_id, pipeline: @deal.pipeline&.name,
          amount_in_cents: @deal.amount_in_cents,
          priority_level: @deal.priority_level,
          score: @deal.score, source: @deal.source,
          contact_type: @deal.contact_type, company_name: @deal.company_name
        },
        contact: {
          id: @deal.contact&.id, name: @deal.contact&.name,
          email: @deal.contact&.email, phone_number: @deal.contact&.phone_number
        }
      }
    end

    def create_task(action)
      title = action[:title].to_s.strip
      return 'título vazio' if title.blank?

      due_in_days = action[:due_in_days].to_i
      @deal.events.create!(
        account: @deal.account, contact: @deal.contact, kind: 'activity',
        schedule_type: 'reminder', title: title,
        scheduled_at: due_in_days.positive? ? due_in_days.days.from_now : nil
      )
      "tarefa criada: #{title}"
    end

    # Notificação do Chatwoot para o responsável, na conversa do negócio.
    # Sem conversa no negócio não há onde ancorar a notificação.
    def notify_assignee
      users = @deal.responsible_users
      return 'sem responsável' if users.empty?
      return 'sem conversa' if @deal.conversation.blank?

      users.each do |user|
        NotificationBuilder.new(
          notification_type: 'conversation_mention', user: user,
          account: @deal.account, primary_actor: @deal.conversation
        ).perform
      end
      'responsáveis notificados'
    end

    def describe_action(action, result)
      type = action.is_a?(Hash) ? (action['type'] || action[:type]).to_s : '?'
      "#{type}: #{result}"
    end

    def record_run(rule, executed)
      @deal.events.create!(
        account: @deal.account, contact: @deal.contact, kind: 'automation_run',
        title: I18n.t('deals.history.automation_run', rule: rule.name, default: "Automation: #{rule.name}"),
        content: executed.join("\n")
      )
    rescue StandardError => e
      ChatwootExceptionTracker.new(e, account: @deal.account).capture_exception
    end
  end
end
