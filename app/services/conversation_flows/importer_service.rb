module ConversationFlows
  # Importar arquivo portátil (ver PortableFlow): cria o fluxo
  # INATIVO, com nome único na conta, remontando as ligações pelos
  # refs. Bloco/gatilho fora das listas do model = erro e nada é
  # criado pela metade (transação). O que não viaja no arquivo
  # (caixa, atendentes etc.) volta como aviso em pt-BR para a pessoa
  # ajustar antes de ativar.
  class ImporterService
    Result = Struct.new(:flow, :flows, :warnings, keyword_init: true)

    # Blocos que precisam de uma escolha da instalação de destino:
    # sem ela o bloco não faz nada, então o aviso é obrigatório.
    MISSING_CONFIG_WARNINGS = {
      'assign_agent' => 'sem atendente escolhido: escolha o atendente no bloco.',
      'add_deal_participant' => 'sem atendente escolhido: escolha o participante no bloco.',
      'assign_deal_agent' => 'sem atendente escolhido: escolha o responsável no bloco.',
      'assign_team' => 'sem equipe escolhida: escolha a equipe no bloco.',
      'apply_sla' => 'sem política de SLA escolhida: escolha a política no bloco.',
      'run_macro' => 'sem macro escolhida: escolha a macro no bloco.',
      'send_file' => 'sem arquivo: envie/escolha o arquivo de novo no bloco.',
      'send_audio' => 'sem áudio: envie/escolha o áudio de novo no bloco.',
      'move_lead_column' => 'sem coluna escolhida: escolha a coluna no bloco.'
    }.freeze

    def initialize(account:, payload:)
      @account = account
      @payload = payload
      @warnings = []
      @removed = []
    end

    # Um arquivo pode trazer vários fluxos ({flows: [...]}): cria
    # todos numa transação só — se um estiver inválido, nada é
    # criado pela metade.
    def perform
      flows = []
      warnings = []
      ConversationFlow.transaction do
        PortableFlow.extract_flows(@payload).each do |flow_data|
          trigger_type = validate_trigger!(flow_data)
          steps_data = validate_steps!(flow_data)
          flows << create_flow!(flow_data, trigger_type, steps_data)
          warnings.concat(build_warnings(flow_data, steps_data))
        end
      end
      Result.new(flow: flows.first, flows: flows, warnings: warnings.uniq)
    rescue ActiveRecord::RecordInvalid => e
      raise PortableFlow::InvalidInput, e.record.errors.full_messages.join('; ')
    end

    private

    def validate_trigger!(flow_data)
      trigger_type = flow_data['trigger_type'].to_s.presence || 'manual'
      return trigger_type if ConversationFlow::TRIGGER_TYPES.include?(trigger_type)

      raise PortableFlow::InvalidInput, "Tipo de gatilho desconhecido: #{trigger_type}."
    end

    def validate_steps!(flow_data)
      steps = flow_data['steps']
      raise PortableFlow::InvalidInput, 'Arquivo sem blocos: a lista de passos está vazia.' unless steps.is_a?(Array) && steps.any?

      normalized = steps.each_with_index.map { |step, index| normalize_step(step, index) }
      refs = normalized.map { |step| step[:ref] }
      raise PortableFlow::InvalidInput, 'Arquivo com refs de bloco repetidos.' if refs.uniq.length != refs.length

      normalized
    end

    def normalize_step(step, index)
      raise PortableFlow::InvalidInput, "Bloco #{index + 1} inválido no arquivo." unless step.is_a?(Hash)

      step = PortableFlow.stringify_keys(step)
      block_type = step['block_type'].to_s
      unless ConversationFlowStep::BLOCK_TYPES.include?(block_type)
        raise PortableFlow::InvalidInput, "Tipo de bloco desconhecido no bloco #{index + 1}: #{block_type.presence || '(vazio)'}."
      end

      {
        ref: step['ref'].to_s.presence || "step_#{index + 1}",
        block_type: block_type,
        position: step['position'].to_i.positive? ? step['position'].to_i : index + 1,
        config: PortableFlow.sanitize(step['config'].is_a?(Hash) ? step['config'] : {}, removed: @removed),
        next_ref: step['next_ref'].presence, true_ref: step['true_ref'].presence, false_ref: step['false_ref'].presence
      }
    end

    def create_flow!(flow_data, trigger_type, steps_data)
      ordered = steps_data.sort_by.with_index { |step, index| [step[:position], index] }
      flow = nil
      ConversationFlow.transaction do
        flow = @account.conversation_flows.create!(
          name: unique_name(flow_data['name']),
          trigger_type: trigger_type,
          trigger_config: PortableFlow.sanitize(flow_data['trigger_config'].is_a?(Hash) ? flow_data['trigger_config'] : {},
                                                removed: @removed),
          inbox_id: nil,
          active: false
        )
        created = ordered.each_with_index.to_h do |step, index|
          [step[:ref], flow.steps.create!(block_type: step[:block_type], position: index + 1, config: {})]
        end
        ordered.each { |step| link_step!(created, step) }
      end
      flow
    end

    # Segunda passada: ligações e destinos guardados no config
    # (casos do switch e tempo esgotado) apontam para os ids novos.
    def link_step!(created, step)
      record = created[step[:ref]]
      record.update!(
        next_step_id: resolve_ref(created, step[:next_ref]),
        true_step_id: resolve_ref(created, step[:true_ref]),
        false_step_id: resolve_ref(created, step[:false_ref]),
        config: remap_config_refs(created, step)
      )
    end

    def remap_config_refs(created, step)
      config = step[:config].deep_dup
      if config['timeout_next_ref'].present?
        config['timeout_next_step_id'] = resolve_ref(created, config.delete('timeout_next_ref'))
      end
      Array(config['cases']).each do |flow_case|
        next unless flow_case.is_a?(Hash) && flow_case['next_ref'].present?

        flow_case['next_step_id'] = resolve_ref(created, flow_case.delete('next_ref'))
      end
      config.delete('next_ref')
      config
    end

    def resolve_ref(created, ref)
      return nil if ref.blank?
      return created[ref].id if created.key?(ref)

      @warnings << "Ligação para bloco inexistente no arquivo (#{ref}) foi ignorada."
      nil
    end

    def unique_name(raw_name)
      base = raw_name.to_s.strip.presence || 'Fluxo importado'
      return base unless name_taken?(base)

      candidate = "#{base} (importado)"
      suffix = 2
      while name_taken?(candidate)
        candidate = "#{base} (importado #{suffix})"
        suffix += 1
      end
      candidate
    end

    def name_taken?(name)
      @account.conversation_flows.exists?(name: name)
    end

    def build_warnings(flow_data, steps_data)
      warnings = ['Fluxo importado inativo: revise os blocos e ative quando estiver pronto.']
      warnings << 'Caixa de entrada não viaja no arquivo: o fluxo vale para todas as caixas até você escolher uma.'
      if flow_data['trigger_type'].to_s == 'webhook'
        warnings << 'Gatilho por webhook: um token novo foi gerado nesta instalação; atualize quem chama o fluxo.'
      end
      audience = flow_data['trigger_config'].is_a?(Hash) ? flow_data['trigger_config']['audience'] : nil
      assignee_mode = audience.is_a?(Hash) ? audience['assignee_mode'].to_s.strip : ''
      if assignee_mode.present? && !%w[any all todos qualquer none].include?(assignee_mode.downcase)
        warnings << 'Filtro de público por atendente (audience): o atendente não viaja no arquivo; escolha o atendente de novo no gatilho.'
      end
      @removed.uniq.each do |key|
        warnings << "Removido na importação: #{PortableFlow.removed_label(key)} (não viaja no arquivo). Escolha de novo no fluxo."
      end
      ordered = steps_data.sort_by.with_index { |step, index| [step[:position], index] }
      ordered.each_with_index { |step, index| warnings.concat(step_warnings(step, index + 1)) }
      (warnings + @warnings).uniq
    end

    def step_warnings(step, position)
      message = MISSING_CONFIG_WARNINGS[step[:block_type]]
      warnings = []
      warnings << "Bloco #{position} (#{step[:block_type]}) #{message}" if message.present?
      if step[:block_type] == 'move_deal_stage' && !step[:config]['next_stage']
        warnings << "Bloco #{position} (move_deal_stage) sem etapa escolhida: escolha a etapa (ou a próxima etapa) no bloco."
      end
      warnings
    end
  end
end
