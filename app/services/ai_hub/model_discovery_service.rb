# frozen_string_literal: true

module AiHub
  # Descobre os modelos de uma credencial (GET {base_url}/models) e grava
  # o catálogo em ai_hub_models, com detecção de gratuito e janela de contexto.
  # A mesma chamada valida a chave: 401 = inválida; erro de rede/timeout não
  # invalida, só marca a credencial com erro (o validador da OpenAI hoje trata
  # erro de rede como válido; o hub é mais conservador).
  class ModelDiscoveryService
    TIMEOUT_SECONDS = 10

    def initialize(credential)
      @credential = credential
    end

    # Valida a chave e sincroniza o catálogo. Exige credencial persistida.
    # Retorna { status:, discovered:, free:, error: }.
    def perform
      fetch = fetch_models
      case fetch[:status]
      when :invalid
        @credential.update!(status: 'invalid', last_error: 'Chave inválida. Confira a chave e tente de novo.')
        { status: :invalid, discovered: 0, free: 0, error: 'Chave inválida. Confira a chave e tente de novo.' }
      when :error
        @credential.update!(status: 'error', last_error: fetch[:error])
        { status: :error, discovered: 0, free: 0, error: fetch[:error] }
      else
        @credential.update!(status: 'ok', last_validated_at: Time.current, last_error: nil)
        begin
          sync!(fetch[:data])
        rescue StandardError => e
          Rails.logger.error("[ai-hub-discovery] sync failed: #{e.class}: #{e.message}")
          { status: :error, discovered: 0, free: 0, error: e.message.to_s.truncate(255) }
        end
      end
    end

    # Só busca a lista, sem gravar nada. Funciona com credencial não salva
    # (o controller usa para validar a chave antes de salvar).
    # Retorna { status: :ok, data: [...] } | { status: :invalid } |
    # { status: :error, error: msg }.
    def fetch_models
      return { status: :invalid } if @credential.base_url.blank?
      return { status: :invalid } if @credential.api_key.blank? &&
                                     !AiHub::Credential::KEYLESS_PROVIDERS.include?(@credential.provider)

      response = connection.get("#{@credential.base_url.chomp('/')}/models") do |req|
        if @credential.provider == 'elevenlabs'
          req.headers['xi-api-key'] = @credential.api_key
        elsif @credential.api_key.present?
          req.headers['Authorization'] = "Bearer #{@credential.api_key}"
        end
        req.headers['Content-Type'] = 'application/json'
      end

      return { status: :invalid } if response.status == 401
      return { status: :error, error: "O provedor respondeu HTTP #{response.status}. Confira a chave e a URL base." } unless response.success?

      { status: :ok, data: parsed_models(response.body) }
    rescue Faraday::Error => e
      Rails.logger.warn("[ai-hub-discovery] #{e.class}: #{e.message}")
      { status: :error, error: e.message.to_s.truncate(255) }
    rescue JSON::ParserError => e
      Rails.logger.warn("[ai-hub-discovery] invalid JSON: #{e.message}")
      { status: :error, error: 'O provedor respondeu num formato inesperado.' }
    rescue URI::InvalidURIError, ArgumentError => e
      Rails.logger.warn("[ai-hub-discovery] invalid base_url: #{e.class}: #{e.message}")
      { status: :error, error: 'URL base inválida. Confira o endereço do provedor.' }
    end

    # Grava/atualiza os modelos descobertos; os que sumiram da lista viram
    # `stale` (o provedor aposentou o modelo — a Groq faz isso). Exige
    # credencial persistida.
    def sync!(items)
      seen_ids = []
      free_count = 0

      items.each do |item|
        model_id = item['id'].to_s
        next if model_id.blank?

        seen_ids << model_id
        attrs = model_attributes(item)
        free_count += 1 if attrs[:is_free]

        model = AiHub::Model.find_or_initialize_by(credential_id: @credential.id, model_id: model_id)
        model.assign_attributes(attrs.merge(discovered_at: Time.current, stale: false))
        model.save!
      end

      @credential.models.where.not(model_id: seen_ids).update_all(stale: true) if seen_ids.any?
      { status: :ok, discovered: seen_ids.size, free: free_count, error: nil }
    end

    private

    def connection
      Faraday.new do |f|
        f.options.timeout = TIMEOUT_SECONDS
        f.options.open_timeout = TIMEOUT_SECONDS
      end
    end

    def parsed_models(body)
      parsed = JSON.parse(body)
      if parsed.is_a?(Array)
        return parsed.filter_map do |m|
          next unless m.is_a?(Hash)

          { 'id' => m['model_id'] || m['id'], 'name' => m['name'] }
        end
      end

      parsed.is_a?(Hash) ? Array(parsed['data'] || parsed['models']) : []
    end

    def model_attributes(item)
      model_id = item['id'].to_s
      {
        model_id: model_id,
        display_name: model_id.sub(/:free\z/, ''),
        is_free: free_model?(item),
        context_window: context_window_for(item),
        max_output_tokens: item['max_output_tokens'],
        pricing: item['pricing'] || {},
        capabilities: item['architecture'] || {}
      }
    end

    def free_model?(item)
      case @credential.provider
      when 'openrouter' then openrouter_free?(item)
      when 'groq', 'ollama' then true
      when 'elevenlabs' then false
      # Gemini/Cerebras/Mistral têm modelo pago/crédito: só contam como
      # grátis se a pessoa marcar "este provedor é gratuito" na chave
      # (conta free tier). Sem isso a bolinha gastaria pago achando grátis.
      else @credential.free_provider?
      end
    end

    def openrouter_free?(item)
      return true if item['id'].to_s.end_with?(':free')

      pricing = item['pricing'] || {}
      [pricing['prompt'], pricing['completion']].all? { |value| value.to_s == '0' }
    end

    def context_window_for(item)
      return item['context_length'] if item['context_length'].present?
      return groq_context_window(item['id']) if @credential.provider == 'groq'

      @credential.default_context_window
    end

    # A Groq devolve só ids em /v1/models — sem contexto e sem preço. Esta
    # tabela preenche o que a API não informa; modelo sem entrada fica com
    # janela desconhecida (entra na rota só se nenhum com janela servir).
    def groq_context_window(model_id)
      groq_models_table.dig(model_id.to_s, 'context_window')
    end

    def groq_models_table
      @groq_models_table ||= begin
        path = Rails.root.join('config/ai_hub/groq_models.yml')
        File.exist?(path) ? YAML.load_file(path) || {} : {}
      end
    end
  end
end
