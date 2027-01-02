module ConversationFlows
  # Chamar um fluxo na mão numa conversa — caminho ÚNICO usado pelo
  # lançador da conversa (lateral/kanban, POST conversation_flows/:id/execute)
  # e pela ação de macro "Iniciar fluxo". As travas são as mesmas nos
  # dois lugares, sem duplicar regra:
  #   conversa existe · fluxo ativo · fluxo da caixa da conversa
  #   (applies_to?) · já rodando nesta conversa · limite de
  #   chamadas/hora · profundidade (travas do ExecutorService#start).
  # Sucesso e falha ficam visíveis: nota privada na conversa com
  # quem chamou (atendente e, na macro, o nome da macro).
  class ManualCallService
    Result = Struct.new(:run, :error_code, :detail, keyword_init: true) do
      def success?
        run.present?
      end
    end

    # Mensagem em português de cada trava, para nota na conversa e
    # para quem chama mostrar na tela sem traduzir código.
    ERROR_MESSAGES = {
      'conversation_not_found' => 'conversa não encontrada',
      'flow_not_found' => 'fluxo não encontrado (pode ter sido excluído)',
      'flow_inactive' => 'fluxo inativo',
      'flow_other_inbox' => 'fluxo de outra caixa de entrada',
      'already_running' => 'este fluxo já está rodando nesta conversa',
      'rate_limited' => 'este fluxo já foi chamado muitas vezes nesta conversa na última hora',
      'depth' => 'muitas automações chamando automações ao mesmo tempo',
      'no_conversation' => 'sem conversa para chamar o fluxo',
      'execute_failed' => 'não foi possível chamar o fluxo'
    }.freeze

    def initialize(flow:, conversation:, user: nil, source_label: nil, macro: nil)
      @flow = flow
      @conversation = conversation
      @user = user
      @source_label = source_label
      @macro = macro
    end

    def perform
      return failure('conversation_not_found') if @conversation.blank?
      return failure('flow_not_found') if @flow.blank?
      return failure('flow_inactive') unless @flow.active?
      return failure('flow_other_inbox') unless @flow.applies_to?(@conversation)

      executor = ExecutorService.new(
        @flow, @conversation,
        variables: { 'disparo' => 'manual', 'chamado_por' => @user&.name.to_s },
        trigger_label: trigger_label
      )
      run = executor.start
      return failure(executor.blocked_reason.presence || 'execute_failed') if run.blank?

      record_call_note(run)
      Result.new(run: run)
    rescue StandardError => e
      Rails.logger.error("ConversationFlow #{@flow&.id} manual call failed: #{e.message}")
      failure('execute_failed', e.message)
    end

    private

    def trigger_label
      base = "manual, chamado por #{@user&.name}"
      @macro.present? ? "#{base} pela macro \"#{@macro.name}\"" : base
    end

    def failure(code, detail = nil)
      record_failure_note(code) if @conversation.present? && @flow.present?
      Result.new(error_code: code, detail: detail)
    end

    def record_call_note(run)
      content = "Fluxo de automação chamado: #{@flow.name} (por #{@user&.name}"
      content += ", pela macro \"#{@macro.name}\"" if @macro.present?
      content += ').'
      create_note(content, run: run)
    end

    # Falha também aparece na conversa (nunca só botão girando):
    # a atendente vê por que o fluxo não entrou.
    def record_failure_note(code)
      reason = ERROR_MESSAGES[code.to_s] || ERROR_MESSAGES['execute_failed']
      content = "Fluxo de automação não chamado: #{@flow.name} — #{reason} (por #{@user&.name}"
      content += ", pela macro \"#{@macro.name}\"" if @macro.present?
      content += ').'
      create_note(content)
    end

    def create_note(content, run: nil)
      attributes = { conversation_flow_id: @flow.id }
      attributes[:conversation_flow_run_id] = run.id if run.present?
      attributes[:macro_id] = @macro.id if @macro.present?
      Messages::MessageBuilder.new(
        @user, @conversation,
        { content: content, private: true, content_attributes: attributes }
      ).perform
    rescue StandardError => e
      Rails.logger.error("ConversationFlow #{@flow&.id} manual call note failed: #{e.message}")
    end
  end
end
