module ConversationFlows
  # Formato portátil do fluxo (exportar/importar/simular): o arquivo
  # que viaja entre instalações NÃO carrega id de caixa, atendente,
  # equipe, etapa, funil, coluna, macro, SLA nem mídia/blob — essas
  # escolhas são da instalação de destino e voltam como aviso na
  # importação. As ligações entre blocos viajam por "ref" (nome
  # temporário do bloco no arquivo), nunca pelo id interno.
  # O trigger_config viaja inteiro (palavras de entrada, palavras de
  # saída/exit_keywords etc.), removendo só as chaves de id.
  module PortableFlow
    FORMAT = 'chatwoot_flow'
    VERSION = 1

    # Entrada inválida (arquivo/pedido): quem chama responde 422 com
    # o motivo, nunca 500 silencioso.
    class InvalidInput < StandardError; end

    # Nome amigável (pt-BR) do que foi removido, para o aviso da
    # importação dizer o que precisa ser escolhido de novo.
    REMOVED_LABELS = {
      'inbox_id' => 'caixa de entrada',
      'agent_id' => 'atendente', 'assignee_id' => 'atendente',
      'transfer_agent_id' => 'atendente de transferência',
      'team_id' => 'equipe', 'transfer_team_id' => 'equipe de transferência',
      'stage_id' => 'etapa do funil', 'exclude_stage_id' => 'etapa excluída do agente de IA',
      'pipeline_id' => 'funil',
      'lead_column_id' => 'coluna do quadro', 'exclude_lead_column_id' => 'coluna excluída do agente de IA',
      'column_custom' => 'coluna personalizada do quadro',
      'macro_id' => 'macro', 'sla_policy_id' => 'política de SLA',
      'flow_media_id' => 'arquivo da biblioteca de mídia',
      'blob_signed_id' => 'arquivo enviado', 'signed_id' => 'arquivo enviado',
      'webhook_token' => 'token de webhook',
      'next_step_id' => 'ligação de bloco por id interno',
      'timeout_next_step_id' => 'destino do tempo esgotado por id interno'
    }.freeze

    module_function

    def removed_label(key)
      REMOVED_LABELS[key.to_s] || key.to_s
    end

    # Cópia limpa de um config (hash/array/escalar): tira chaves *_id
    # e token, converte ligação interna para ref quando há mapa
    # (exportação) e coluna personalizada ("custom:123") vira vazia.
    # As chaves removidas são acumuladas em +removed+ para aviso.
    def sanitize(value, ref_by_id: {}, removed: [])
      case value
      when Hash then sanitize_hash(value, ref_by_id, removed)
      when Array then value.map { |item| sanitize(item, ref_by_id: ref_by_id, removed: removed) }
      else value
      end
    end

    def sanitize_hash(hash, ref_by_id, removed)
      hash.each_with_object({}) do |(raw_key, value), result|
        key = raw_key.to_s
        case key
        when 'next_step_id', 'timeout_next_step_id'
          ref = ref_by_id[value.to_i] if value.present?
          if ref.present?
            result[key.sub('_step_id', '_ref')] = ref
          elsif value.present?
            removed << key
          end
        when 'targetUid', 'uid', 'id'
          # uid/id internos (tela do construtor ou banco): nunca viajam.
          next
        when 'column'
          if value.to_s.start_with?('custom:')
            removed << 'column_custom'
            result[key] = ''
          else
            result[key] = value
          end
        else
          if key.end_with?('_id') || key == 'webhook_token'
            removed << key if value.present?
          else
            result[key] = sanitize(value, ref_by_id: ref_by_id, removed: removed)
          end
        end
      end
    end

    # Pacote com vários fluxos num arquivo só ({flows: [{...}, {...}]},
    # como no Typebot): devolve a lista; arquivo de um fluxo só vira
    # lista de um. Importar cria todos de uma vez.
    def extract_flows(raw)
      raise InvalidInput, 'Arquivo de fluxo inválido: esperado um objeto JSON.' unless raw.is_a?(Hash)

      raw = stringify_keys(raw)
      check_format!(raw)
      flows = raw['flows']
      return [extract_flow(raw)] unless flows.is_a?(Array)

      raise InvalidInput, 'Pacote de fluxos vazio: a lista flows está vazia.' if flows.empty?

      flows.map { |flow| extract_flow(flow.is_a?(Hash) ? flow : {}) }
    end

    # Aceita o fluxo direto ({name, trigger_type, steps}), embrulhado
    # ({flow: {...}}) e o arquivo inteiro ({format, version, flow: {...}}).
    def extract_flow(raw)
      raise InvalidInput, 'Arquivo de fluxo inválido: esperado um objeto JSON.' unless raw.is_a?(Hash)

      raw = stringify_keys(raw)
      candidate = raw['flow'].is_a?(Hash) ? stringify_keys(raw['flow']) : raw
      check_format!(raw)
      if candidate['flow'].is_a?(Hash)
        check_format!(candidate)
        candidate = stringify_keys(candidate['flow'])
      end
      candidate
    end

    def check_format!(hash)
      format = hash['format'].presence
      raise InvalidInput, "Formato não reconhecido: #{format}. Esperado #{FORMAT}." if format.present? && format != FORMAT

      version = hash['version']
      return if version.blank? || version.to_i <= VERSION

      raise InvalidInput, "Versão #{version} do arquivo ainda não é suportada (máxima #{VERSION})."
    end

    def stringify_keys(hash)
      hash.each_with_object({}) { |(key, value), result| result[key.to_s] = value }
    end
  end
end
