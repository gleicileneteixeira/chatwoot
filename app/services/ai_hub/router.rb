# frozen_string_literal: true

module AiHub
  # Rota única de IA do sistema (hub-ia-projeto.md §1 e §5). Toda chamada de
  # IA passa por aqui: o roteador escolhe um modelo gratuito com janela de
  # contexto suficiente, tenta até 3 vezes com fallback em 429/5xx/timeout e
  # registra uso/erro por (credencial, modelo). Sem candidato utilizável, cai
  # no fallback legado (a credencial que quem chama já usaria); sem nada,
  # devolve nil/erro. Nenhum outro código monta chamada a provedor.
  class Router
    # Valor guardado em account.captain_models[feature] quando a usuária
    # escolhe "Automático (Hub)" no dropdown do Captain: não é um modelo de
    # verdade — o roteador ignora como preferido e escolhe pela política.
    HUB_AUTO_MODEL = 'ai_hub_auto'.freeze

    MAX_ATTEMPTS = 3
    RETRYABLE_STATUSES = [429, 404, 500, 502, 503, 504].freeze
    # 1 token ≈ 4 caracteres (mesma regra do TOKEN_LIMIT do Captain).
    CHARS_PER_TOKEN = 4
    CHAT_TIMEOUT_SECONDS = 60

    class << self
      # Há pelo menos uma credencial ativa com modelo gratuito utilizável?
      def available?(account:)
        candidates(account: account).any?
      end

      alias enabled? available?

      # Chamada completa por HTTP cru (endpoint OpenAI-compatível) com
      # fallback automático. Retorna { message:, usage:, model:,
      # credential_id:, provider: } ou { error:, error_code: }.
      def chat(feature:, account:, messages:, max_output_tokens: nil, preferred_model: nil, legacy: nil)
        excluded = []
        last_error = { error: no_model_message(account), error_code: 401 }

        MAX_ATTEMPTS.times do
          resolution = resolve_credential(
            feature: feature, account: account, preferred_model: preferred_model,
            legacy: legacy, exclude: excluded, messages: messages,
            max_output_tokens: max_output_tokens
          )
          break if resolution.nil?

          started_at = Process.clock_gettime(Process::CLOCK_MONOTONIC)
          response = post_chat_completion(resolution, messages, max_output_tokens)
          latency_ms = ((Process.clock_gettime(Process::CLOCK_MONOTONIC) - started_at) * 1000).round

          if response[:ok]
            record_success(resolution, usage: response[:usage], latency_ms: latency_ms)
            return {
              message: response[:content], usage: response[:usage], model: resolution[:model],
              credential_id: resolution[:credential_id], provider: resolution[:provider]
            }
          end

          record_failure(resolution, error: response[:error])
          excluded << [resolution[:credential_id], resolution[:model_id]] if resolution[:credential_id]
          last_error = { error: response[:error], error_code: response[:status] }
          break unless retryable_status?(response[:status])
        end

        last_error
      end

      # Melhor candidato para uma chamada: { api_key:, api_base:, model:,
      # model_id:, source:, credential_id:, provider: } ou nil. Não grava nada.
      # `legacy` é a credencial que quem chama já usaria ({ api_key:, api_base:,
      # source: }) — último recurso quando o hub não tem candidato.
      def resolve_credential(feature:, account:, preferred_model: nil, legacy: nil, exclude: [], messages: nil,
                             max_output_tokens: nil)
        preferred = preferred_hub_model(feature: feature, account: account, preferred_model: preferred_model)
        ordered = candidates(
          account: account, exclude: exclude, messages: messages, max_output_tokens: max_output_tokens
        )

        if preferred.present?
          hit = ordered.find { |_, model| model.model_id == preferred }
          ordered = [hit, *ordered.reject { |pair| pair == hit }] if hit
        end

        pair = ordered.first
        return hub_resolution(pair) if pair

        legacy_resolution(legacy, preferred_model, feature, account) if legacy.present? && !free_only?(account)
      end

      # Executa o bloco com uma credencial resolvida; em erro retentável,
      # grava a falha e tenta o próximo candidato (até max_attempts). O bloco
      # recebe a resolução e devolve o resultado; o sucesso (com usage) é
      # registrado. Sem credencial, devolve nil sem chamar o bloco.
      def with_credential(feature:, account:, preferred_model: nil, legacy: nil, messages: nil,
                          max_output_tokens: nil, max_attempts: MAX_ATTEMPTS)
        excluded = []
        last_error = nil
        resolution = nil

        max_attempts.times do
          resolution = resolve_credential(
            feature: feature, account: account, preferred_model: preferred_model,
            legacy: legacy, exclude: excluded, messages: messages,
            max_output_tokens: max_output_tokens
          )
          return nil if resolution.nil?

          started_at = Process.clock_gettime(Process::CLOCK_MONOTONIC)
          begin
            result = yield resolution
          rescue StandardError => e
            record_failure(resolution, error: e)
            excluded << [resolution[:credential_id], resolution[:model_id]] if resolution[:credential_id]
            last_error = e
            next if retryable_error?(e)

            raise
          end

          latency_ms = ((Process.clock_gettime(Process::CLOCK_MONOTONIC) - started_at) * 1000).round
          record_success(resolution, usage: result.is_a?(Hash) ? result[:usage] : nil, latency_ms: latency_ms)
          return result
        end

        raise last_error if last_error

        nil
      end

      def record_success(resolution, usage: nil, latency_ms: nil)
        return if resolution.blank? || resolution[:credential_id].blank?

        stat = AiHub::ModelStat.for(credential_id: resolution[:credential_id], model_id: resolution[:model_id])
        stat.record_success!(usage: usage, latency_ms: latency_ms)
      end

      def record_failure(resolution, error:)
        return if resolution.blank? || resolution[:credential_id].blank?

        stat = AiHub::ModelStat.for(credential_id: resolution[:credential_id], model_id: resolution[:model_id])
        stat.record_failure!(error: error)
      end

      def retryable_error?(error)
        return true if error.is_a?(Faraday::TimeoutError) || error.is_a?(Faraday::ConnectionFailed)
        return true if ruby_llm_retryable?(error)

        status = error_status_code(error)
        status.present? && RETRYABLE_STATUSES.include?(status)
      end

      private

      # Candidatos (credencial, modelo) ordenados pela política do §5:
      # grátis primeiro (bolinha ligada: só grátis), janela suficiente,
      # maior contexto primeiro, desempate por menos falhas seguidas,
      # rodízio por último sucesso e descoberta mais antiga.
      def candidates(account:, exclude: [], messages: nil, max_output_tokens: nil)
        credentials = AiHub::Credential.for_account(account).usable.text_providers.includes(:models)
        pairs = credentials.flat_map do |credential|
          models = free_only?(account) ? credential.models.usable : credential.models.enabled.fresh
          models.map { |model| [credential, model] }
        end
        pairs = pairs.reject { |_, model| model.in_cooldown? }
        pairs = pairs.reject { |credential, model| exclude.include?([credential.id, model.model_id]) }
        pairs = filter_by_window(pairs, messages, max_output_tokens)

        stats = stats_by_pair(pairs)
        pairs.sort do |(cred_a, model_a), (cred_b, model_b)|
          free_cmp = (model_b.is_free ? 1 : 0) <=> (model_a.is_free ? 1 : 0)
          next free_cmp unless free_cmp.zero?

          window_cmp = (model_b.context_window || -1) <=> (model_a.context_window || -1)
          next window_cmp unless window_cmp.zero?

          fails_a = stats[[cred_a.id, model_a.model_id]]&.consecutive_failures || 0
          fails_b = stats[[cred_b.id, model_b.model_id]]&.consecutive_failures || 0
          fails_cmp = fails_a <=> fails_b
          next fails_cmp unless fails_cmp.zero?

          # Rodízio entre chaves equivalentes (ex.: 10 contas Groq com o
          # mesmo modelo): quem respondeu há mais tempo vai primeiro, em
          # vez de esgotar sempre a mesma chave.
          last_a = stats[[cred_a.id, model_a.model_id]]&.last_success_at || Time.at(0)
          last_b = stats[[cred_b.id, model_b.model_id]]&.last_success_at || Time.at(0)
          last_cmp = last_a <=> last_b
          next last_cmp unless last_cmp.zero?

          (model_a.discovered_at || Time.at(0)) <=> (model_b.discovered_at || Time.at(0))
        end
      end

      def stats_by_pair(pairs)
        return {} if pairs.empty?

        credential_ids = pairs.map { |credential, _| credential.id }.uniq
        AiHub::ModelStat.where(credential_id: credential_ids)
                        .index_by { |stat| [stat.credential_id, stat.model_id] }
      end

      # Só entram modelos cuja janela comporta o input estimado + a saída
      # pedida; se nenhum com janela conhecida comporta, entram os de janela
      # desconhecida. Sem mensagens para estimar, não filtra.
      def filter_by_window(pairs, messages, max_output_tokens)
        return pairs if messages.blank?

        needed = estimated_input_tokens(messages) + (max_output_tokens || 0)
        fitting = pairs.select { |_, model| model.context_window.present? && model.context_window >= needed }
        return fitting if fitting.any?

        pairs.select { |_, model| model.context_window.nil? }
      end

      def estimated_input_tokens(messages)
        chars = Array(messages).sum { |message| (message[:content] || message['content'] || '').to_s.length }
        chars / CHARS_PER_TOKEN
      end

      def hub_resolution((credential, model))
        {
          api_key: credential.api_key,
          api_base: credential.base_url.chomp('/'),
          model: model.model_id,
          model_id: model.model_id,
          source: :hub,
          credential_id: credential.id,
          provider: credential.provider
        }
      end

      def free_only?(account)
        account.nil? || !account.respond_to?(:ai_hub_free_only?) || account.ai_hub_free_only?
      end

      def no_model_message(account)
        if free_only?(account)
          'Sem modelo gratuito disponível no Hub. Conecte outra chave gratuita ou desligue "Somente IAs gratuitas".'
        else
          'Nenhum modelo de IA utilizável no Hub. Conecte uma chave em Integrações, Hub de IA.'
        end
      end

      def legacy_resolution(legacy, preferred_model, feature, _account = nil)
        # Bolinha ligada: nunca cai no legado (pode ser pago).
        return nil if legacy.blank? || legacy[:api_key].blank?

        model = preferred_model.presence
        model = nil if model == HUB_AUTO_MODEL
        model ||= default_model_for(feature)

        {
          api_key: legacy[:api_key],
          api_base: legacy[:api_base],
          model: model,
          model_id: nil,
          source: legacy[:source] || :system,
          credential_id: nil,
          provider: 'legacy'
        }
      end

      def default_model_for(feature)
        return Llm::Config::DEFAULT_MODEL if feature.blank?

        Llm::FeatureRouter.resolve(feature: feature, account: nil)[:model]
      rescue Llm::FeatureRouter::UnknownFeatureError
        Llm::Config::DEFAULT_MODEL
      end

      # Modelo preferido: o que quem chama já resolveu (ou o override da
      # feature), desde que seja um modelo de verdade — o sentinel do Hub
      # automático não é modelo e é ignorado.
      def preferred_hub_model(feature:, account:, preferred_model: nil)
        model = preferred_model.presence
        return model if model.present? && model != HUB_AUTO_MODEL
        return nil if feature.blank?

        resolved = Llm::FeatureRouter.resolve(feature: feature, account: account)[:model]
        resolved == HUB_AUTO_MODEL ? nil : resolved
      rescue Llm::FeatureRouter::UnknownFeatureError
        nil
      end

      def post_chat_completion(resolution, messages, max_output_tokens)
        body = { model: resolution[:model], messages: messages, stream: false }
        body[:max_completion_tokens] = max_output_tokens if max_output_tokens

        response = chat_connection.post("#{resolution[:api_base].chomp('/')}/chat/completions") do |req|
          req.headers['Authorization'] = "Bearer #{resolution[:api_key]}"
          req.headers['Content-Type'] = 'application/json'
          req.body = body.to_json
        end

        parse_chat_response(response)
      rescue Faraday::TimeoutError, Faraday::ConnectionFailed => e
        { ok: false, error: e.message.to_s.truncate(255), status: nil }
      rescue Faraday::Error => e
        { ok: false, error: e.message.to_s.truncate(255), status: nil }
      rescue JSON::ParserError
        { ok: false, error: 'Invalid response from provider', status: nil }
      end

      def parse_chat_response(response)
        parsed = JSON.parse(response.body) if response.body.present?
        unless response.success?
          message = parsed&.dig('error', 'message') || parsed&.dig('error') || "HTTP #{response.status}"
          return { ok: false, error: message.to_s.truncate(255), status: response.status }
        end

        content = parsed&.dig('choices', 0, 'message', 'content')
        return { ok: false, error: 'Empty response from provider', status: response.status } if content.blank?

        { ok: true, content: content, usage: parsed&.dig('usage') || {} }
      end

      def chat_connection
        Faraday.new do |f|
          f.options.timeout = CHAT_TIMEOUT_SECONDS
          f.options.open_timeout = 10
        end
      end

      def retryable_status?(status)
        status.nil? || RETRYABLE_STATUSES.include?(status)
      end

      def ruby_llm_retryable?(error)
        %w[RateLimitError NotFoundError ServerError ServiceUnavailableError].any? do |name|
          defined?(RubyLLM) && RubyLLM.const_defined?(name, false) && error.is_a?(RubyLLM.const_get(name))
        end
      end

      def error_status_code(error)
        return error.response[:status] if error.respond_to?(:response) && error.response.is_a?(Hash)

        match = error.message.match(/\b(429|404|500|502|503|504)\b/)
        match && match[1].to_i
      end
    end
  end
end
