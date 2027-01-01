module ConversationFlows
  # Simular/testar o fluxo em memória: NÃO cria execução, conversa
  # nem mensagem, não mexe em etiqueta/status/card e não chama
  # webhook/IA de verdade — registra "seria enviado/chamado" no log.
  # As respostas simuladas são consumidas nos blocos que esperam o
  # cliente; delay não espera de verdade, só registra.
  #
  # É um serviço próprio, sem depender do ExecutorService (outra
  # frente mexe nele): a lógica de condição/ligação é duplicada aqui
  # de forma simples e independente — se a regra do executor mudar,
  # este arquivo precisa acompanhar.
  class SimulatorService
    MAX_STEPS = 100
    MAX_INPUT_STEPS = 500

    # read_json/http_request/ai_extract/send_email podem ainda não
    # estar na lista do model nesta branch (quem adiciona é a frente
    # do motor); a simulação aceita os quatro: read_json executa de
    # verdade sobre as variáveis, os outros três só registram no log
    # o que seria chamado/extraído/enviado, sem chamar nada.
    EXTRA_BLOCK_TYPES = %w[read_json http_request ai_extract send_email].freeze

    # Validação da captura (capture_input): tipo -> nome amigável
    # para o log/mensagem padrão. Apelidos em pt-BR também valem.
    VALIDATION_LABELS = {
      'phone' => 'telefone', 'email' => 'email', 'number' => 'número', 'date' => 'data'
    }.freeze
    VALIDATION_ALIASES = {
      'telefone' => 'phone', 'celular' => 'phone', 'e-mail' => 'email',
      'numero' => 'number', 'número' => 'number', 'data' => 'date'
    }.freeze
    DEFAULT_MAX_ATTEMPTS = 3
    MAX_ATTEMPTS_LIMIT = 10

    # A UI grava contact_custom_attribute/current_time e
    # is_empty/is_not_empty/greater_than_or_equal/less_than_or_equal;
    # os nomes curtos (contact_custom/hour/empty/...) também valem.
    SOURCE_ALIASES = {
      'contact_custom_attribute' => 'contact_custom', 'custom_attribute' => 'contact_custom',
      'current_time' => 'hour', 'current_hour' => 'hour', 'hora' => 'hour',
      'received_message' => 'received', 'sent_message' => 'sent',
      'contact' => 'contact_name', 'variable_value' => 'variable'
    }.freeze
    OPERATOR_ALIASES = {
      'is_empty' => 'empty', 'is_not_empty' => 'not_empty',
      'greater_than_or_equal' => 'greater_or_equal', 'greater_or_equal_to' => 'greater_or_equal',
      'less_than_or_equal' => 'less_or_equal', 'less_or_equal_to' => 'less_or_equal',
      'not_equal' => 'not_equals', 'different' => 'not_equals', 'contains_text' => 'contains'
    }.freeze

    def initialize(flow:, replies: [], variables: {}, contact: {}, timezone: nil)
      @timezone = timezone
      @flow_payload = flow
      @replies_input = replies
      @variables_input = variables
      @contact_input = contact
      @log = []
      @messages = []
      @variables = {}
      @status = nil
      @waiting_for_reply = false
      @waiting_for_human = false
      @halted = false
      @pending_delay = 0
      @waiting_options = []
    end

    def perform
      prepare!
      walk
      result
    rescue PortableFlow::InvalidInput
      raise
    rescue StandardError => e
      @status = 'failed'
      log("Erro na simulação: #{e.message}")
      result
    end

    private

    # ---------- entrada ----------

    def prepare!
      flow = PortableFlow.extract_flow(@flow_payload.is_a?(Hash) ? { 'flow' => @flow_payload } : @flow_payload)
      validate_trigger!(flow)
      @trigger_config = flow['trigger_config'].is_a?(Hash) ? PortableFlow.stringify_keys(flow['trigger_config']) : {}
      @exit_keywords = keyword_list(@trigger_config['exit_keywords'] || @trigger_config['exit_keyword'])
      @replies = validate_replies!
      @variables = validate_hash!(@variables_input, 'variables').transform_keys(&:to_s)
      @contact = validate_hash!(@contact_input, 'contact').transform_keys(&:to_s)
      @steps = normalize_steps!(flow)
      log("Simulação do fluxo \"#{flow['name'].presence || 'sem nome'}\" (nada é enviado de verdade).")
      log_audience_filter
      log_schedule_window
      keywords = keyword_list(@trigger_config['keywords'] || @trigger_config['keyword'])
      if keywords.any?
        first = @replies.first.to_s.downcase
        unless keywords.any? { |k| first.include?(k.downcase) }
          @status = 'waiting'
          @waiting_for_reply = true
          @halted = true
          log("Aguardando a palavra-chave do gatilho (#{keywords.join(', ')}).")
        else
          @replies = @replies.drop(1)
          @variables['last_reply'] = first
          @variables['mensagem_recebida'] = first
        end
      end
    end

    def validate_trigger!(flow)
      trigger_type = flow['trigger_type'].to_s.presence
      return if trigger_type.blank? || ConversationFlow::TRIGGER_TYPES.include?(trigger_type)

      raise PortableFlow::InvalidInput, "Tipo de gatilho desconhecido: #{trigger_type}."
    end

    def validate_replies!
      return [] if @replies_input.blank?
      raise PortableFlow::InvalidInput, 'replies deve ser uma lista de textos.' unless @replies_input.is_a?(Array)

      @replies_input.map(&:to_s)
    end

    def validate_hash!(value, name)
      return {} if value.blank?
      raise PortableFlow::InvalidInput, "#{name} deve ser um objeto." unless value.is_a?(Hash)

      value
    end

    def normalize_steps!(flow)
      steps = flow['steps']
      raise PortableFlow::InvalidInput, 'Fluxo sem blocos para simular.' unless steps.is_a?(Array) && steps.any?
      raise PortableFlow::InvalidInput, "Fluxo grande demais para simular (máximo #{MAX_INPUT_STEPS} blocos)." if steps.length > MAX_INPUT_STEPS

      normalized = steps.each_with_index.map { |step, index| normalize_step!(step, index) }
      refs = normalized.map { |step| step[:ref] }
      raise PortableFlow::InvalidInput, 'Blocos com ref repetido na simulação.' if refs.uniq.length != refs.length

      ordered = normalized.sort_by.with_index { |step, index| [step[:position], index] }
      ordered.each_with_index { |step, index| step[:display_position] = index + 1 }
      @by_ref = ordered.index_by { |step| step[:ref] }
      ordered
    end

    # O painel de teste manda uid como ref e timeout_next_step_id /
    # casos com uid=ref: todas essas formas de ligação são aceitas.
    def normalize_step!(step, index)
      raise PortableFlow::InvalidInput, "Bloco #{index + 1} inválido na simulação." unless step.is_a?(Hash)

      step = PortableFlow.stringify_keys(step)
      block_type = step['block_type'].to_s
      allowed = ConversationFlowStep::BLOCK_TYPES + EXTRA_BLOCK_TYPES
      unless allowed.include?(block_type)
        raise PortableFlow::InvalidInput, "Tipo de bloco desconhecido no bloco #{index + 1}: #{block_type.presence || '(vazio)'}."
      end

      {
        ref: (step['ref'] || step['uid'] || step['id'] || "step_#{index + 1}").to_s,
        block_type: block_type,
        position: step['position'].to_i.positive? ? step['position'].to_i : index + 1,
        config: step['config'].is_a?(Hash) ? PortableFlow.stringify_keys(step['config']) : {},
        next_ref: ref_value(step['next_ref'] || step['nextUid'] || step['next_step_id']),
        true_ref: ref_value(step['true_ref'] || step['trueUid'] || step['true_step_id']),
        false_ref: ref_value(step['false_ref'] || step['falseUid'] || step['false_step_id'])
      }
    end

    def ref_value(value)
      value.to_s.presence
    end

    def keyword_list(value)
      list = value.is_a?(Array) ? value : value.to_s.split(/[,\n;]/)
      list.map { |keyword| keyword.to_s.strip }.reject(&:blank?)
    end

    # ---------- filtro de público / janela (só registra; teste continua) ----------

    def log_audience_filter
      audience = @trigger_config['audience']
      return unless audience.is_a?(Hash) && audience.present?

      audience = PortableFlow.stringify_keys(audience)
      reasons = audience_filter_reasons(audience)
      if reasons.any?
        log("Filtro de público (audience): no disparo real este contato não entraria no fluxo (#{reasons.join('; ')}). " \
            'O teste continua só para mostrar o caminho.')
      end
      mode = audience['assignee_mode'].to_s.strip
      return if mode.blank? || %w[any all todos qualquer none].include?(mode.downcase)

      log("Filtro de atendente (audience.assignee_mode=#{mode}): a simulação não tem atendente da conversa; " \
          'no disparo real esse filtro pode barrar o fluxo.')
    end

    def audience_filter_reasons(audience)
      reasons = []
      phone = digits(@contact['phone_number'] || @contact['phone'])
      reasons << 'telefone fora da lista incluída' if phone_listed?(audience, %w[include_phones phones], phone) == false
      reasons << 'telefone na lista excluída' if phone_listed?(audience, %w[exclude_phones], phone)
      labels = @contact.key?('labels') ? Array(@contact['labels']).map { |label| label.to_s.downcase } : nil
      include_labels = keyword_list(audience['include_labels'] || audience['labels']).map(&:downcase)
      exclude_labels = keyword_list(audience['exclude_labels']).map(&:downcase)
      reasons << 'sem etiqueta incluída' if labels && include_labels.any? && (labels & include_labels).empty?
      reasons << 'com etiqueta excluída' if labels && (labels & exclude_labels).any?
      reasons << 'campo personalizado diferente do filtro' if custom_attribute_filtered?(audience)
      reasons
    end

    # true = está na lista, false = lista existe e não está, nil = sem lista/telefone.
    def phone_listed?(audience, keys, phone)
      list = keys.flat_map { |key| keyword_list(audience[key]) }.map { |item| digits(item) }.reject(&:blank?)
      return nil if list.empty? || phone.blank?

      list.any? { |item| phone.end_with?(item) || item.end_with?(phone) }
    end

    def custom_attribute_filtered?(audience)
      filter = audience['custom_attribute']
      key = filter.is_a?(Hash) ? (filter['key'] || filter['name'] || filter['field']) : audience['custom_attribute_key']
      expected = filter.is_a?(Hash) ? filter['value'] : audience['custom_attribute_value']
      return false if key.blank? || expected.blank?

      actual = contact_custom_attributes[key.to_s]
      actual.to_s.strip.downcase != expected.to_s.strip.downcase
    end

    def log_schedule_window
      schedule = @trigger_config['schedule']
      return unless schedule.is_a?(Hash) && schedule.present?

      schedule = PortableFlow.stringify_keys(schedule)
      return if schedule_allows_now?(schedule)

      log('Janela de horário (schedule): agora está fora da janela configurada; no disparo real o fluxo não rodaria. ' \
          'O teste continua só para mostrar o caminho.')
    end

    # Melhor esforço sobre o formato gravado pela UI: dias +
    # início/fim. Sem formato reconhecível, não afirma nada.
    def schedule_allows_now?(schedule)
      now = account_now
      days = schedule['days'] || schedule['weekdays'] || schedule['week_days'] || schedule['dias']
      return false if days.present? && !schedule_day_match?(Array(days), now)

      start_at = schedule_minutes(schedule['start'] || schedule['start_time'] || schedule['from'] || schedule['inicio'])
      end_at = schedule_minutes(schedule['end'] || schedule['end_time'] || schedule['to'] || schedule['fim'])
      return true if start_at.nil? || end_at.nil?

      current = (now.hour * 60) + now.min
      end_at >= start_at ? current.between?(start_at, end_at) : (current >= start_at || current <= end_at)
    end

    def schedule_day_match?(days, now)
      names = %w[sun mon tue wed thu fri sat]
      pt_names = %w[dom seg ter qua qui sex sab]
      days.any? do |day|
        text = day.to_s.strip.downcase
        if text.match?(/\A\d+\z/)
          number = text.to_i
          number == now.wday || (number == 7 && now.wday.zero?)
        else
          names[now.wday].start_with?(text.first(3)) || pt_names[now.wday].start_with?(text.first(3).tr('á', 'a'))
        end
      end
    end

    def schedule_minutes(value)
      match = value.to_s.strip.match(/\A(\d{1,2})(?::(\d{2}))?\z/)
      return nil unless match

      (match[1].to_i * 60) + match[2].to_i
    end

    # ---------- caminhada ----------

    def walk
      return if @halted
      step = @steps.find { |item| item[:block_type] == 'start' } || @steps.first
      count = 0
      while step.present?
        count += 1
        if count > MAX_STEPS
          @status = 'failed'
          log("Limite de #{MAX_STEPS} blocos atingido: provável loop no fluxo, simulação encerrada.")
          break
        end
        log("Bloco #{step[:display_position]}: #{step[:block_type]}")
        step = process(step)
      end
      @status ||= 'completed'
      log('Simulação concluída.') if @status == 'completed'
    end

    def process(step)
      case step[:block_type]
      when 'start' then advance(step)
      when 'send_text' then simulate_send_text(step)
      when 'send_file', 'send_audio' then simulate_send_file(step)
      when 'send_buttons', 'send_list' then simulate_interactive(step)
      when 'wait_reply' then simulate_wait(step)
      when 'capture_input' then simulate_capture(step)
      when 'condition' then simulate_condition(step)
      when 'switch' then simulate_switch(step)
      when 'delay' then simulate_delay(step)
      when 'set_variable' then simulate_set_variable(step)
      when 'read_json' then simulate_read_json(step)
      when 'http_request' then simulate_http_request(step)
      when 'ai_extract' then simulate_ai_extract(step)
      when 'send_email' then simulate_send_email(step)
      when 'send_webhook' then simulate_webhook(step)
      when 'ai_agent' then simulate_ai_agent(step)
      else simulate_action(step)
      end
    end

    def advance(step, condition_result = nil)
      target = next_after(step, condition_result)
      if target.blank?
        log("Bloco #{step[:display_position]} sem próximo: fluxo termina aqui.") unless @halted
      elsif manual_link?(step, condition_result)
        log("Ligação manual: bloco #{step[:display_position]} -> bloco #{target[:display_position]} (#{target[:block_type]}).")
      end
      target
    end

    def next_after(step, condition_result = nil)
      config = step[:config]
      if step[:block_type] == 'condition' && !condition_result.nil?
        branch_ref = condition_result ? step[:true_ref] : step[:false_ref]
        return @by_ref[branch_ref] if branch_ref.present? && @by_ref.key?(branch_ref)
        return nil if config[condition_result ? 'true_no_next' : 'false_no_next']
      end
      return @by_ref[step[:next_ref]] if step[:next_ref].present? && @by_ref.key?(step[:next_ref])
      if step[:next_ref].present?
        log("Ligação para bloco inexistente (#{step[:next_ref]}): fluxo termina aqui.")
        return nil
      end
      return nil if config['no_next']

      @steps[step[:display_position]]
    end

    def manual_link?(step, condition_result)
      return step[:true_ref].present? if step[:block_type] == 'condition' && condition_result == true
      return step[:false_ref].present? if step[:block_type] == 'condition' && condition_result == false

      step[:next_ref].present?
    end

    # ---------- blocos de mensagem / espera ----------

    def simulate_send_text(step)
      text = interpolate(step[:config]['text'].to_s)
      if text.blank?
        log('Enviar texto pulado: texto vazio.')
        return advance(step)
      end

      deliver_message(text)
      log("Mensagem seria enviada: #{text.truncate(160)}")
      advance(step)
    end

    def simulate_send_file(step)
      label = step[:block_type] == 'send_audio' ? 'Áudio' : 'Arquivo'
      name = step[:config]['file_name'].to_s.strip
      caption = interpolate(step[:config]['caption'].to_s)
      shown = caption.presence || "[#{label} seria enviado#{name.present? ? ": #{name}" : ''}]"
      deliver_message(shown)
      log("#{label} seria enviado#{name.present? ? " (#{name})" : ''}#{caption.present? ? " com legenda: #{caption.truncate(120)}" : ''}.")
      advance(step)
    end

    def simulate_interactive(step)
      kind = step[:block_type] == 'send_list' ? 'Lista' : 'Botões'
      options = interactive_options(step)
      text = interpolate(step[:config]['text'].to_s)
      deliver_message(text.presence || 'Escolha uma opção:', options: options)
      @waiting_options = options
      log("#{kind} seriam enviados: #{options.join(' | ')}.")
      return advance(step) if step[:config]['wait_reply'] == false

      reply = wait_for_reply(field: step[:config]['field'].presence || 'resposta')
      return nil if @halted

      log("Escolha simulada: #{reply.truncate(120)}")
      advance(step)
    end

    def interactive_options(step)
      limit = step[:block_type] == 'send_list' ? 10 : 3
      options = Array(step[:config]['options']).filter_map do |option|
        title = interpolate(option.is_a?(Hash) ? (option['title'] || option[:title]).to_s : option.to_s).strip
        title.presence
      end
      log("Só as primeiras #{limit} opções seriam enviadas (limite do WhatsApp).") if options.length > limit
      options.first(limit)
    end

    def simulate_wait(step, field: nil)
      prompt = interpolate((step[:config]['text'] || step[:config]['question'] || step[:config]['prompt']).to_s)
      deliver_message(prompt) if prompt.present?
      wait_for_reply(field: field)
      return nil if @halted

      advance(step)
    end

    # Captura com validação (validation_type phone/email/number/
    # date): resposta inválida NÃO grava o campo, manda a
    # validation_message pedindo de novo e consome a próxima
    # resposta simulada, até max_attempts tentativas. Esgotou:
    # registra no log e segue o fluxo sem gravar o campo.
    # Sem validation_type reconhecido, captura direta como antes.
    def simulate_capture(step)
      config = step[:config]
      field = config['field'].presence || 'resposta'
      prompt = interpolate((config['text'] || config['question'] || config['prompt']).to_s)
      deliver_message(prompt) if prompt.present?
      validation_type = normalize_validation_type(config['validation_type'])
      return capture_once(step, field) if validation_type.blank?

      max_attempts = capture_max_attempts(config)
      attempt = 0
      loop do
        attempt += 1
        reply = wait_for_reply
        return nil if @halted

        if valid_capture?(validation_type, reply)
          @variables[field] = reply
          log("Validação #{VALIDATION_LABELS[validation_type]} aprovada para #{field} (tentativa #{attempt} de #{max_attempts}).")
          return advance(step)
        end
        if attempt >= max_attempts
          log("Validação #{VALIDATION_LABELS[validation_type]}: tentativas esgotadas (#{max_attempts}) " \
              "para #{field}; seguindo o fluxo sem gravar o campo.")
          return advance(step)
        end
        message = interpolate(config['validation_message'].to_s).presence || default_validation_message(validation_type)
        deliver_message(message)
        log("Resposta inválida para #{field} (esperado #{VALIDATION_LABELS[validation_type]}): " \
            "pedindo de novo (tentativa #{attempt} de #{max_attempts}): #{message.truncate(160)}")
      end
    end

    def capture_once(step, field)
      wait_for_reply(field: field)
      return nil if @halted

      advance(step)
    end

    def normalize_validation_type(value)
      type = value.to_s.strip.downcase
      type = VALIDATION_ALIASES[type] || type
      VALIDATION_LABELS.key?(type) ? type : nil
    end

    def capture_max_attempts(config)
      attempts = config['max_attempts'].to_i
      attempts = DEFAULT_MAX_ATTEMPTS if attempts < 1
      [attempts, MAX_ATTEMPTS_LIMIT].min
    end

    def default_validation_message(validation_type)
      {
        'phone' => 'Esse telefone não parece completo. Me manda com DDD, por favor (ex.: 11 99999-9999).',
        'email' => 'Esse email não parece válido. Me manda de novo, por favor (ex.: nome@exemplo.com).',
        'number' => 'Preciso de um número válido. Me manda só o número, por favor.',
        'date' => 'Essa data não parece válida. Me manda no formato dia/mês/ano, por favor (ex.: 25/12/2026).'
      }[validation_type]
    end

    def valid_capture?(validation_type, reply)
      text = reply.to_s.strip
      case validation_type
      when 'phone'
        return false unless text.match?(/\A[+\d][\d\s().-]*\z/)

        digits(text).length.between?(10, 15)
      when 'email' then text.match?(/\A[^@\s]+@[^@\s]+\.[^@\s]+\z/)
      when 'number'
        text.match?(/\A[+-]?\d+(?:[.,]\d+)?\z/) || text.match?(/\A[+-]?\d{1,3}(?:\.\d{3})+(?:,\d+)?\z/)
      when 'date' then valid_date_text?(text)
      else true
      end
    end

    # Aceita dd/mm/aaaa, dd-mm-aaaa e aaaa-mm-dd, só data real
    # (31/02 não passa).
    def valid_date_text?(text)
      parts = if (match = text.match(%r{\A(\d{1,2})[/-](\d{1,2})[/-](\d{4})\z}))
                [match[3].to_i, match[2].to_i, match[1].to_i]
              elsif (match = text.match(/\A(\d{4})-(\d{1,2})-(\d{1,2})\z/))
                [match[1].to_i, match[2].to_i, match[3].to_i]
              end
      parts.present? && Date.valid_date?(*parts)
    end

    # Consome a próxima resposta simulada. Palavra de saída
    # (exit_keywords) encerra o teste ali: bot pausado, humano
    # chamado — status 'waiting' com waiting_for_reply=false e
    # waiting_for_human=true no payload.
    def wait_for_reply(field: nil)
      if @replies.empty?
        @status = 'waiting'
        @waiting_for_reply = true
        @halted = true
        log('Aguardando resposta do cliente: informe uma resposta simulada para continuar o teste.')
        return nil
      end
      reply = @replies.shift
      @variables['last_reply'] = reply
      @variables['mensagem_recebida'] = reply
      @variables[field] = reply if field.present?
      log("Resposta simulada do cliente: #{reply.truncate(120)}")
      check_exit_keywords(reply)
      reply
    end

    def check_exit_keywords(reply)
      keyword = @exit_keywords.find { |item| reply.downcase.include?(item.downcase) }
      return if keyword.blank?

      @status = 'waiting'
      @waiting_for_reply = false
      @waiting_for_human = true
      @halted = true
      log("palavra de saída: bot pausado, humano chamado (\"#{keyword}\").")
    end

    def deliver_message(text, options: [])
      @messages << { text: text, options: options, delay_before: (@messages.any? ? safety_delay_seconds : 0) + @pending_delay }
      @pending_delay = 0
      @variables['last_sent'] = text
      @variables['mensagem_enviada'] = text
    end

    # ---------- condição / switch ----------

    def simulate_condition(step)
      result = evaluate_condition(step[:config])
      log("Condição (#{source_label(step[:config])} #{operator_label(step[:config])} \"#{step[:config]['value']}\"): #{result ? 'sim' : 'não'}.")
      advance(step, result)
    end

    def simulate_switch(step)
      Array(step[:config]['cases']).each_with_index do |flow_case, index|
        next unless flow_case.is_a?(Hash)

        case_config = PortableFlow.stringify_keys(flow_case)
        merged = step[:config].merge(case_config)
        next unless evaluate_condition(merged)

        log("Switch caso #{index + 1} bateu.")
        return nil if case_config['no_next']

        target_ref = ref_value(case_config['next_ref'] || case_config['next_step_id'] || case_config['targetUid'])
        return @by_ref[target_ref] if target_ref.present? && @by_ref.key?(target_ref)

        return advance(step)
      end
      log('Switch: nenhum caso bateu.')
      advance(step)
    end

    def evaluate_condition(config)
      actual = condition_source_value(config)
      expected = interpolate(config['value'].to_s)
      matches?(actual, normalize_operator(config['operator']), expected)
    end

    def normalize_source(config)
      source = config['source'].to_s.strip.presence || 'received'
      SOURCE_ALIASES[source] || source
    end

    def normalize_operator(operator)
      value = operator.to_s.strip.presence || 'contains'
      OPERATOR_ALIASES[value] || value
    end

    def source_label(config)
      { 'received' => 'recebida', 'sent' => 'enviada', 'contact_name' => 'nome do contato',
        'contact_phone' => 'telefone do contato', 'contact_email' => 'email do contato',
        'contact_custom' => 'campo do contato', 'variable' => 'variável', 'hour' => 'hora atual' }[normalize_source(config)] ||
        normalize_source(config)
    end

    def operator_label(config)
      normalize_operator(config['operator'])
    end

    def condition_source_value(config)
      field = (config['field'] || config['variable'] || config['custom_field'] || config['key'] || config['name']).to_s
      case normalize_source(config)
      when 'sent' then @variables['last_sent'].to_s.presence || @variables['mensagem_enviada'].to_s
      when 'contact_name' then @contact['name'].to_s
      when 'contact_phone' then (@contact['phone_number'] || @contact['phone']).to_s
      when 'contact_email' then @contact['email'].to_s
      when 'contact_custom' then contact_custom_attributes[field].to_s
      when 'variable' then @variables[field].to_s
      when 'hour' then account_now.hour.to_s
      else @variables['last_reply'].to_s.presence || @variables['mensagem_recebida'].to_s
      end
    end

    def contact_custom_attributes
      attrs = @contact['custom_attributes']
      attrs.is_a?(Hash) ? attrs.transform_keys(&:to_s) : {}
    end

    # Comparação numérica lê o número inicial do texto
    # ("5 - Excelente" >= 4), igual à UI/executor novos.
    def matches?(actual, operator, expected)
      actual_text = actual.to_s.strip
      expected_text = expected.to_s.strip
      case operator
      when 'empty' then actual_text.empty?
      when 'not_empty' then actual_text.present?
      when 'equals' then equal_values?(actual_text, expected_text)
      when 'not_equals' then !equal_values?(actual_text, expected_text)
      when 'greater_than', 'less_than', 'greater_or_equal', 'less_or_equal'
        numeric_compare(actual_text, operator, expected_text)
      when 'starts_with' then expected_text.present? && actual_text.downcase.start_with?(expected_text.downcase)
      when 'ends_with' then expected_text.present? && actual_text.downcase.end_with?(expected_text.downcase)
      when 'not_contains' then expected_text.present? && !actual_text.downcase.include?(expected_text.downcase)
      else expected_text.present? && actual_text.downcase.include?(expected_text.downcase)
      end
    end

    def equal_values?(actual, expected)
      actual_number = leading_number(actual)
      expected_number = leading_number(expected)
      return actual_number == expected_number if !actual_number.nil? && !expected_number.nil? && numeric_text?(actual) && numeric_text?(expected)

      actual.downcase == expected.downcase
    end

    def numeric_compare(actual, operator, expected)
      actual_number = leading_number(actual)
      expected_number = leading_number(expected)
      return false if actual_number.nil? || expected_number.nil?

      case operator
      when 'greater_than' then actual_number > expected_number
      when 'less_than' then actual_number < expected_number
      when 'greater_or_equal' then actual_number >= expected_number
      else actual_number <= expected_number
      end
    end

    def leading_number(text)
      match = text.to_s.strip.match(/\A[+-]?\d+(?:[.,]\d+)?/)
      match && match[0].tr(',', '.').to_f
    end

    def numeric_text?(text)
      text.to_s.strip.match?(/\A[+-]?\d+(?:[.,]\d+)?\z/)
    end

    # ---------- demais blocos ----------

    # Mesmo delay de segurança do executor: padrão 3s, mínimo 2s, nunca zero.
    def safety_delay_seconds
      raw = @trigger_config['safety_delay_seconds']
      seconds = raw.to_i
      seconds = 3 if raw.blank? || seconds <= 0
      seconds.clamp(2, 60)
    end

    def simulate_delay(step)
      config = step[:config]
      seconds = config['seconds'].to_i + (config['minutes'].to_i * 60) + (config['hours'].to_i * 3600)
      @pending_delay += seconds
      log("Delay de #{seconds}s (a janela de teste espera esse tempo).")
      advance(step)
    end

    def simulate_set_variable(step)
      field = step[:config]['field'].to_s.strip
      if field.present?
        @variables[field] = interpolate(step[:config]['value'].to_s)
        log("Variável #{field} definida: #{@variables[field].to_s.truncate(120)}")
      else
        log('Definir variável pulado: campo vazio.')
      end
      advance(step)
    end

    # read_json de verdade sobre as variáveis, no contrato real da
    # UI/motor: config {source_variable, path, field}, onde
    # source_variable é a ORIGEM (JSON em texto ou objeto), path é o
    # caminho (ex.: "cliente.nome", "itens.0.id"; vazio = documento
    # inteiro) e field é o DESTINO. Apelidos antigos de destino
    # (target/save_as/...) e de origem (source/variable/from) ainda
    # valem, mas field NUNCA é origem. Valor gravado como texto
    # (hash/array viram JSON), igual ao motor. Caminho inexistente
    # ou JSON inválido: erro visível no log, nada gravado e o teste
    # continua, como no executor.
    READ_JSON_MISSING = Object.new.freeze

    def simulate_read_json(step)
      config = step[:config]
      target = (config['field'] || config['target'] || config['target_field'] || config['save_as'] ||
                config['destination'] || config['output'] || config['result_field']).to_s.strip
      value, error = read_json_value(config)
      if error.present?
        log("Erro no bloco read_json: #{error}")
      elsif target.blank?
        log('Erro no bloco read_json: campo de destino (field) não configurado.')
      else
        @variables[target] = value.is_a?(Hash) || value.is_a?(Array) ? value.to_json : value.to_s
        log("read_json: #{target} = #{@variables[target].truncate(160)}")
      end
      advance(step)
    end

    def read_json_value(config)
      source = (config['source_variable'] || config['source'] || config['variable'] || config['from']).to_s.strip
      raw = if config['text'].present?
              interpolate(config['text'].to_s)
            else
              return [nil, 'variável de origem (source_variable) não configurada.'] if source.blank?
              return [nil, "variável {{#{source}}} vazia ou inexistente."] unless @variables.key?(source) && @variables[source].present?

              @variables[source]
            end
      parsed = raw.is_a?(String) ? JSON.parse(raw) : raw
      path = (config['path'] || config['json_path'] || config['key']).to_s.strip
      value = dig_path(parsed, path)
      if value.equal?(READ_JSON_MISSING)
        origin = source.present? ? "{{#{source}}}" : 'texto configurado'
        return [nil, "caminho \"#{path}\" não encontrado em #{origin} (nada gravado)."]
      end

      [value, nil]
    rescue JSON::ParserError => e
      [nil, "JSON inválido na origem (#{e.message.truncate(80)})."]
    end

    def dig_path(value, path)
      return value if path.blank?

      path.split('.').reduce(value) do |current, segment|
        case current
        when Hash
          return READ_JSON_MISSING unless current.key?(segment) || current.key?(segment.to_sym)

          current.key?(segment) ? current[segment] : current[segment.to_sym]
        when Array
          return READ_JSON_MISSING unless segment.match?(/\A\d+\z/) && segment.to_i < current.length

          current[segment.to_i]
        else
          return READ_JSON_MISSING
        end
      end
    end

    # http_request NÃO chama de verdade: registra "chamaria METHOD
    # url" e os mapeamentos da resposta (mappings) gravam vazio,
    # com log, porque não há resposta real na simulação.
    def simulate_http_request(step)
      config = step[:config]
      url = interpolate(config['url'].to_s).strip
      method = (config['method'].presence || 'GET').to_s.upcase
      if url.blank?
        log('HTTP pulado: URL vazia (nada chamado na simulação).')
      else
        log("chamaria #{method} #{url} (não chamado na simulação).")
      end
      http_mappings(config).each do |field, path|
        @variables[field] = ''
        log("Mapeamento HTTP #{field}#{path.present? ? " (#{path})" : ''} gravado vazio na simulação (sem resposta real).")
      end
      advance(step)
    end

    # mappings: lista de {field/variable/target/name, path/json_path/
    # key} ou objeto {campo: caminho}. Campo único de resposta
    # (save_as/response_field/field) também entra como mapeamento.
    def http_mappings(config)
      raw = config['mappings'] || config['response_mappings'] || config['save_mappings']
      mappings = case raw
                 when Array
                   raw.filter_map do |item|
                     next unless item.is_a?(Hash)

                     item = PortableFlow.stringify_keys(item)
                     field = (item['field'] || item['variable'] || item['target'] || item['name']).to_s.strip
                     [field, (item['path'] || item['json_path'] || item['key']).to_s.strip] if field.present?
                   end
                 when Hash
                   raw.filter_map do |field, path|
                     [field.to_s.strip, path.to_s.strip] if field.to_s.strip.present?
                   end
                 else
                   []
                 end
      single = (config['save_as'] || config['response_field'] || config['field']).to_s.strip
      mappings << [single, ''] if single.present? && mappings.none? { |field, _path| field == single }
      mappings
    end

    # ai_extract NÃO chama IA: registra para onde extrairia e não
    # grava nada (o campo fica como estava).
    def simulate_ai_extract(step)
      config = step[:config]
      field = (config['field'] || config['target'] || config['save_as'] || config['variable']).to_s.strip
      instruction = interpolate((config['instruction'] || config['prompt'] || config['description']).to_s).strip
      if field.blank?
        log('IA extrairia, mas o campo de destino (field) não está configurado (nada gravado na simulação).')
      else
        suffix = instruction.present? ? " Instrução: #{instruction.truncate(120)}" : ''
        log("IA extrairia para {{#{field}}} (não chamado na simulação; nada gravado).#{suffix}")
      end
      advance(step)
    end

    # send_email NÃO envia: registra destinatário e assunto.
    def simulate_send_email(step)
      config = step[:config]
      to = interpolate((config['to'] || config['to_email'] || config['email'] || config['recipient']).to_s).strip
      subject = interpolate((config['subject'] || config['assunto']).to_s).strip
      recipient = to.presence || '(destinatário não configurado)'
      log("enviaria email para #{recipient} assunto #{subject.presence || '(sem assunto)'} (não enviado na simulação).")
      advance(step)
    end

    def simulate_webhook(step)
      url = interpolate(step[:config]['url'].to_s).strip
      method = (step[:config]['method'].presence || 'POST').to_s.upcase
      log(url.present? ? "Webhook seria chamado: #{method} #{url} (não chamado na simulação)." : 'Webhook pulado: URL vazia.')
      advance(step)
    end

    def simulate_ai_agent(step)
      config = step[:config]
      stop_keyword = config['stop_keyword'].to_s.strip.downcase
      if stop_keyword.present? && @variables['last_reply'].to_s.downcase.include?(stop_keyword)
        log("Agente de IA pararia pela palavra de parada (#{stop_keyword}) e transferiria para humano.")
        return advance(step)
      end
      name = config['agent_name'].presence || 'agente de IA'
      log("Agente de IA (#{name}) seria chamado pelo Hub de IA (não chamado na simulação).")
      deliver_message('[Resposta do agente de IA seria gerada aqui]')
      advance(step)
    end

    # Ações que mexeriam na conversa/card: só registra o que seria
    # feito, sem tocar em nada.
    def simulate_action(step)
      log(action_description(step))
      advance(step)
    end

    def action_description(step)
      config = step[:config]
      labels = Array(config['labels']).map(&:to_s).reject(&:blank?).join(', ')
      case step[:block_type]
      when 'change_status' then "Status da conversa seria alterado para #{config['status']}."
      when 'add_labels' then "Etiquetas seriam adicionadas à conversa: #{labels}."
      when 'remove_labels' then "Etiquetas seriam removidas da conversa: #{labels}."
      when 'add_contact_labels' then "Etiquetas seriam adicionadas ao contato: #{labels}."
      when 'remove_contact_labels' then "Etiquetas seriam removidas do contato: #{labels}."
      when 'assign_agent' then 'Conversa seria atribuída ao atendente configurado.'
      when 'unassign_agent' then 'Atendente seria removido da conversa.'
      when 'assign_team' then 'Conversa seria atribuída à equipe configurada.'
      when 'unassign_team' then 'Equipe seria removida da conversa.'
      when 'resolve_conversation' then 'Conversa seria resolvida.'
      when 'reopen_conversation' then 'Conversa seria reaberta.'
      when 'snooze_conversation' then "Conversa seria adiada por #{config['hours'].presence || 24}h."
      when 'send_private_note' then "Nota privada seria criada: #{interpolate(config['text'].to_s).truncate(160)}"
      when 'notify_agent'
        message = config['message'].present? ? ": #{interpolate(config['message'].to_s).truncate(120)}" : ''
        "Atendente seria notificado#{message}."
      when 'move_deal_stage'
        config['next_stage'] ? 'Card seria movido para a próxima etapa do funil.' : 'Card seria movido para a etapa configurada.'
      when 'create_deal' then "Negócio seria criado: #{interpolate((config['name'].presence || '{{contato.nome}}').to_s)}."
      when 'move_lead_column' then "Lead seria movido para a coluna #{config['column'].presence || 'configurada'}."
      when 'remove_lead_column' then 'Lead seria tirado da coluna personalizada.'
      when 'win_deal' then 'Negócio seria marcado como ganho.'
      when 'lose_deal'
        reason = config['lost_reason'].present? ? ": #{interpolate(config['lost_reason'].to_s)}" : ''
        "Negócio seria marcado como perdido#{reason}."
      when 'create_deal_task' then "Tarefa seria criada no negócio: #{interpolate((config['title'].presence || 'Retornar contato').to_s)}."
      when 'add_deal_participant' then 'Participante seria adicionado ao negócio.'
      when 'assign_deal_agent' then 'Responsável do negócio seria alterado para o atendente configurado.'
      when 'set_deal_priority' then "Prioridade do negócio seria definida como #{config['priority']}."
      when 'set_conversation_priority' then "Prioridade da conversa seria definida como #{config['priority']}."
      when 'apply_sla' then 'Política de SLA configurada seria aplicada à conversa.'
      when 'run_macro' then 'Macro configurada seria executada na conversa.'
      else "Bloco #{step[:block_type]} seria executado (sem ação na simulação)."
      end
    end

    # ---------- variáveis / interpolação ----------

    def interpolate(text)
      values = interpolation_values
      text.to_s.gsub(/\{\{\s*([\w.]+)\s*\}\}/) { values[Regexp.last_match(1)].to_s }
    end

    # Mesmo relógio do executor: fuso da conta, senão
    # America/Sao_Paulo. Sem isso o teste mostrava "Boa tarde"
    # às 9h29 (hora UTC do servidor) e o fluxo real, certo.
    def account_now
      timezone = @timezone.to_s
      timezone = 'America/Sao_Paulo' unless ActiveSupport::TimeZone[timezone].present?
      Time.current.in_time_zone(timezone)
    end

    def interpolation_values
      now = account_now
      values = {
        'saudacao' => greeting(now.hour), 'greeting' => greeting(now.hour),
        'hora' => now.strftime('%H:%M'), 'time' => now.strftime('%H:%M'),
        'data' => now.strftime('%d/%m/%Y'),
        'contato.nome' => @contact['name'], 'contact.name' => @contact['name'],
        'contato.telefone' => @contact['phone_number'] || @contact['phone'],
        'contact.phone' => @contact['phone_number'] || @contact['phone'],
        'contato.email' => @contact['email'], 'contact.email' => @contact['email'],
        'agente.nome' => '', 'agent.name' => '', 'negocio.nome' => '', 'deal.name' => '',
        'negocio.valor' => '', 'deal.value' => '', 'etapa' => '', 'stage' => '',
        'funil' => '', 'pipeline' => ''
      }
      contact_custom_attributes.each { |key, value| values["contato.#{key}"] = value }
      @variables.each { |key, value| values[key.to_s] = value.is_a?(Hash) || value.is_a?(Array) ? value.to_json : value }
      values
    end

    # Mesmas faixas do executor: 05:00–11:59 Bom dia,
    # 12:00–17:59 Boa tarde, resto Boa noite.
    def greeting(hour)
      case hour
      when 5..11 then 'Bom dia'
      when 12..17 then 'Boa tarde'
      else 'Boa noite'
      end
    end

    def digits(value)
      value.to_s.gsub(/\D/, '')
    end

    def log(entry)
      @log << { entry: entry }
    end

    def result
      {
        status: @status || 'failed',
        log: @log,
        messages: @messages,
        variables: @variables,
        waiting_for_reply: @waiting_for_reply,
        waiting_for_human: @waiting_for_human,
        waiting_options: @waiting_for_reply ? @waiting_options : []
      }
    end
  end
end
