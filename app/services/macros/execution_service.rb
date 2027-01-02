class Macros::ExecutionService < ActionService
  # Delay de segurança anti-ban da macro (pacote 45): disparo de
  # mensagem/anexo (e o "Iniciar fluxo", que dispara mensagem pelo
  # fluxo) sai espaçado em fila POR CAIXA/NÚMERO — mínimo de 3s
  # entre um disparo e o próximo na mesma caixa, mesmo em conversas
  # diferentes e mesmo clicando a macro em várias conversas de uma
  # vez. As outras ações (etiqueta, atribuir, status, nota privada,
  # webhook...) rodam na hora, sem espera.
  #
  # A execução anda em etapas: quando precisa esperar (delay de
  # segurança ou ação "Esperar" manual), agenda a continuação no
  # MacrosExecutionStepJob e devolve a tela na hora — nada de
  # travar atendente nem segurar worker dormindo.
  #
  # "Esperar" manual SOMA ao mínimo: mensagem -> Esperar 10s ->
  # mensagem sai 13s depois da primeira (10 do Esperar + 3 do
  # mínimo), nunca zera o mínimo. Esperar antes da primeira
  # mensagem espera só o tempo manual.
  #
  # Idempotência (Redis $alfred, sem migration):
  # - trava por macro+conversa enquanto roda: clicar duas vezes não
  #   duplica, avisa na conversa que já está rodando;
  # - chave por execução+índice da ação: entrega duplicada do job
  #   não reenvia mensagem já disparada;
  # - portão de envio atômico por caixa: dois disparos simultâneos
  #   na mesma caixa nunca saem colados.
  SAFETY_DELAY_SECONDS = 3
  SEND_ACTIONS = %w[send_message send_attachment start_flow].freeze
  # Teto da trava "já rodando": soma dos Esperar da macro + folga.
  LOCK_BASE_TTL = 10.minutes.to_i

  def initialize(macro, conversation, user)
    super(conversation)
    @macro = macro
    @account = macro.account
    @user = user
    Current.user = user
  end

  # index/execution_id/safety_debt são o estado da etapa quando a
  # execução volta do job agendado. Chamada normal (botão, fluxo
  # chamando macro) usa os padrões e começa do zero.
  def perform(index: 0, execution_id: nil, safety_debt: 0, sent_before: false)
    execution_id ||= SecureRandom.uuid
    if index.zero? && !acquire_running_lock(execution_id)
      record_note("Macro \"#{@macro.name}\" já está rodando nesta conversa; o clique repetido foi ignorado para não duplicar.")
      return :already_running
    end

    run_from(index, execution_id, safety_debt.to_i, sent_before)
  ensure
    Current.reset
  end

  private

  def run_from(index, execution_id, safety_debt, sent_before)
    actions = Array(@macro.actions)
    while index < actions.length
      action = actions[index].with_indifferent_access
      name = action[:action_name].to_s
      # Re-check the model allowlist at execution time: never dispatch an
      # arbitrary method name stored in the actions payload.
      unless Macro::ACTIONS_ATTRS.include?(name)
        index += 1
        next
      end

      if name == 'wait_delay'
        return schedule_continuation(index + 1, execution_id, wait_seconds(action[:action_params]),
                                     sent_before ? SAFETY_DELAY_SECONDS : 0, sent_before)
      end

      if SEND_ACTIONS.include?(name) && sendable?(name, action[:action_params], execution_id, index)
        wait = safety_wait(execution_id, index, safety_debt)
        if wait.positive?
          return schedule_continuation(index, execution_id, wait, 0, sent_before)
        end

        sent_before = true
        safety_debt = 0
      end

      execute_action(name, action[:action_params], execution_id, index)
      index += 1
      refresh_running_lock(execution_id)
    end
    release_running_lock(execution_id)
    :completed
  end

  # Agenda a próxima etapa e mantém a trava "já rodando" viva pelo
  # tempo da espera (+ folga), para clique repetido no meio do
  # Esperar também não duplicar.
  def schedule_continuation(index, execution_id, wait, safety_debt, sent_before)
    refresh_running_lock(execution_id, extra_ttl: wait)
    MacrosExecutionStepJob.set(wait: wait.seconds).perform_later(
      @macro, @conversation, @user,
      execution_id: execution_id, index: index,
      safety_debt: safety_debt, sent_before: sent_before
    )
    :scheduled
  end

  def wait_seconds(params)
    seconds = Array(params).first.to_i
    seconds.clamp(Macro::WAIT_DELAY_MIN_SECONDS, Macro::WAIT_DELAY_MAX_SECONDS)
  end

  # Quanto esperar antes deste disparo: o maior entre a dívida do
  # Esperar manual (soma garantida) e o espaço livre do portão da
  # caixa. Zero = pode disparar agora (e o portão já marcou o
  # horário deste disparo atomicamente).
  def safety_wait(execution_id, index, safety_debt)
    return safety_debt if safety_debt.positive?
    # Entrega duplicada desta etapa: não consome o portão de novo;
    # execute_action vai barrar pela chave de idempotência.
    return 0 if action_claimed?(execution_id, index)

    claim_send_slot
  end

  # Portão atômico por caixa/número: se o último disparo da caixa
  # foi há menos de 3s, devolve o restante; senão marca agora como
  # último disparo e devolve 0. Lua para dois workers simultâneos
  # nunca passarem juntos.
  SEND_SLOT_SCRIPT = <<~LUA
    local last = tonumber(redis.call('GET', KEYS[1]) or '0')
    local now = tonumber(ARGV[1])
    local delay = tonumber(ARGV[2])
    if last > 0 and (now - last) < delay then
      return math.ceil(delay - (now - last))
    end
    redis.call('SET', KEYS[1], now, 'EX', 3600)
    return 0
  LUA

  def claim_send_slot
    $alfred.with do |redis|
      redis.eval(SEND_SLOT_SCRIPT, keys: [send_slot_key],
                                   argv: [Time.current.to_f, SAFETY_DELAY_SECONDS]).to_i
    end
  rescue StandardError => e
    # Redis fora do ar não pode virar rajada: espera o mínimo e
    # tenta de novo na continuação (a trava de idempotência segue
    # valendo quando o Redis voltar).
    Rails.logger.error("Macro safety gate unavailable: #{e.message}")
    SAFETY_DELAY_SECONDS
  end

  def send_slot_key
    "macro_send_slot:inbox:#{@conversation.inbox_id}"
  end

  # Só consome o portão quem realmente vai disparar: conversa de
  # tweet, mensagem vazia, anexo sem arquivo e fluxo
  # inexistente/inativo/outra caixa falham visível sem segurar a
  # fila das outras conversas. A nota de falha do start_flow sai
  # uma vez só por execução (chave própria), porque sendable? é
  # conferido antes do portão e de novo na execução da ação.
  def sendable?(name, params, execution_id = nil, index = nil)
    return false if conversation_a_tweet?

    case name
    when 'send_message'
      Array(params).first.to_s.strip.present?
    when 'send_attachment'
      @macro.files.attached? && ActiveStorage::Blob.where(id: Array(params)).exists?
    when 'start_flow'
      flow = find_flow(params)
      reason =
        if flow.blank?
          'fluxo não encontrado (pode ter sido excluído)'
        elsif !flow.active?
          "fluxo \"#{flow.name}\" está inativo"
        elsif !flow.applies_to?(@conversation)
          "fluxo \"#{flow.name}\" é de outra caixa de entrada"
        end
      return true if reason.blank?

      if execution_id.blank? || claim_note_once(execution_id, index)
        record_note("Macro \"#{@macro.name}\": #{reason}; ação Iniciar fluxo pulada.")
      end
      false
    else
      false
    end
  end

  def claim_note_once(execution_id, index)
    $alfred.with do |redis|
      redis.set("macro_note:#{execution_id}:#{index}", '1', nx: true, ex: 7.days.to_i)
    end
  rescue StandardError
    true
  end

  def execute_action(name, params, execution_id, index)
    return if SEND_ACTIONS.include?(name) && !sendable?(name, params, execution_id, index)
    return unless claim_action(execution_id, index)

    send(name, params)
  rescue StandardError => e
    ChatwootExceptionTracker.new(e, account: @account).capture_exception
    # Ação interna que falhou com certeza pode ser tentada de novo
    # numa reentrega; disparo de mensagem NÃO: pode ter saído, e
    # repetir duplicaria para o cliente. Falha fica visível.
    release_action_claim(execution_id, index) unless SEND_ACTIONS.include?(name)
    record_note("Macro \"#{@macro.name}\": ação #{name} falhou (#{e.message}). As outras ações continuaram.")
  end

  # --- Idempotência / trava "já rodando" (Redis $alfred) ---

  def action_claim_key(execution_id, index)
    "macro_action:#{execution_id}:#{index}"
  end

  def action_claimed?(execution_id, index)
    $alfred.with { |redis| redis.exists?(action_claim_key(execution_id, index)) }
  rescue StandardError
    false
  end

  def claim_action(execution_id, index)
    $alfred.with do |redis|
      redis.set(action_claim_key(execution_id, index), '1', nx: true, ex: 7.days.to_i)
    end
  end

  def release_action_claim(execution_id, index)
    $alfred.with { |redis| redis.del(action_claim_key(execution_id, index)) }
  rescue StandardError
    nil
  end

  def running_lock_key
    "macro_running:#{@macro.id}:#{@conversation.id}"
  end

  def lock_ttl(extra = 0)
    total_wait = Array(@macro.actions).sum do |action|
      action = action.with_indifferent_access
      action[:action_name].to_s == 'wait_delay' ? wait_seconds(action[:action_params]) : 0
    end
    LOCK_BASE_TTL + total_wait + extra.to_i
  end

  def acquire_running_lock(execution_id)
    $alfred.with do |redis|
      redis.set(running_lock_key, execution_id, nx: true, ex: lock_ttl)
    end
  rescue StandardError => e
    Rails.logger.error("Macro running lock unavailable: #{e.message}")
    true
  end

  def refresh_running_lock(execution_id, extra_ttl: 0)
    $alfred.with do |redis|
      redis.expire(running_lock_key, lock_ttl(extra_ttl)) if redis.get(running_lock_key) == execution_id
    end
  rescue StandardError
    nil
  end

  def release_running_lock(execution_id)
    $alfred.with do |redis|
      redis.del(running_lock_key) if redis.get(running_lock_key) == execution_id
    end
  rescue StandardError
    nil
  end

  def record_note(content)
    Messages::MessageBuilder.new(
      @user, @conversation.reload,
      { content: content, private: true, content_attributes: { macro_id: @macro.id } }
    ).perform
  rescue StandardError => e
    Rails.logger.error("Macro note failed: #{e.message}")
  end

  # --- Ações ---

  def assign_agent(agent_ids)
    agent_ids = agent_ids.map { |id| id == 'self' ? @user.id : id }
    super(agent_ids)
  end

  def add_private_note(message)
    return if conversation_a_tweet?

    params = { content: message[0], private: true }

    # Added reload here to ensure conversation us persistent with the latest updates
    mb = Messages::MessageBuilder.new(@user, @conversation.reload, params)
    mb.perform
  end

  def send_message(message)
    return if conversation_a_tweet?

    params = { content: message[0], private: false }

    # Added reload here to ensure conversation us persistent with the latest updates
    mb = Messages::MessageBuilder.new(@user, @conversation.reload, params)
    mb.perform
  end

  def send_attachment(blob_ids)
    return if conversation_a_tweet?

    return unless @macro.files.attached?

    blobs = ActiveStorage::Blob.where(id: blob_ids)

    return if blobs.blank?

    params = { content: nil, private: false, attachments: blobs }

    # Added reload here to ensure conversation us persistent with the latest updates
    mb = Messages::MessageBuilder.new(@user, @conversation.reload, params)
    mb.perform
  end

  def send_webhook_event(webhook_url)
    payload = @conversation.webhook_data.merge(event: 'macro.executed')
    WebhookJob.perform_later(webhook_url.first, payload)
  end

  # "Esperar" nunca executa direto: run_from agenda a continuação
  # antes de chegar aqui. Método existe para a allowlist não
  # quebrar se algo chamar fora do caminho em etapas.
  def wait_delay(_params)
    nil
  end

  # "Iniciar fluxo": mesmo caminho/travas do lançador manual da
  # conversa (caixa, ativo, já rodando, limite/hora), com registro
  # de quem chamou (macro + atendente) na nota privada. O delay de
  # segurança da macro já espaçou este disparo; dentro do fluxo
  # vale o pace próprio dele (pacote 44). Falha (ex.: já rodando)
  # fica visível na conversa pela nota do ManualCallService e não
  # trava as outras ações da macro.
  def start_flow(params)
    flow = find_flow(params)
    return if flow.blank?

    ConversationFlows::ManualCallService.new(
      flow: flow, conversation: @conversation, user: @user, macro: @macro
    ).perform
  end

  def find_flow(params)
    flow_id = Array(params).first.to_i
    return nil if flow_id <= 0

    @account.conversation_flows.find_by(id: flow_id)
  end
end
