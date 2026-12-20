require 'rails_helper'

# Simulação em memória: nada é criado/enviado de verdade; respostas
# simuladas são consumidas, palavra de saída pausa o bot e chama
# humano, e os aliases da UI (fontes/operadores) são aceitos.
RSpec.describe ConversationFlows::SimulatorService do
  def simulate(flow, replies: [], variables: {}, contact: {})
    described_class.new(flow: flow, replies: replies, variables: variables, contact: contact).perform
  end

  def log_text(result)
    result[:log].map { |entry| entry[:entry] }.join("\n")
  end

  let(:basic_flow) do
    {
      'name' => 'Oi', 'trigger_type' => 'message_received',
      'trigger_config' => { 'exit_keywords' => ['humano'] },
      'steps' => [
        { 'ref' => 'a', 'block_type' => 'start', 'position' => 1, 'config' => {}, 'next_ref' => 'b' },
        { 'ref' => 'b', 'block_type' => 'send_text', 'position' => 2,
          'config' => { 'text' => '{{saudacao}}, {{contato.nome}}! São {{hora}}.' } },
        { 'ref' => 'c', 'block_type' => 'capture_input', 'position' => 3, 'config' => { 'field' => 'nota' } },
        { 'ref' => 'd', 'block_type' => 'condition', 'position' => 4,
          'config' => { 'source' => 'variable', 'field' => 'nota', 'operator' => 'greater_than_or_equal', 'value' => '4' },
          'true_ref' => 'e', 'false_ref' => 'f' },
        { 'ref' => 'e', 'block_type' => 'send_text', 'position' => 5, 'config' => { 'text' => 'Que bom!', 'no_next' => true } },
        { 'ref' => 'f', 'block_type' => 'send_text', 'position' => 6, 'config' => { 'text' => 'Vamos melhorar.' } }
      ]
    }
  end

  it 'walks the flow, interpolates variables and reads the leading number' do
    result = simulate(basic_flow, replies: ['5 - Excelente'], contact: { 'name' => 'Maria' })

    expect(result[:status]).to eq('completed')
    expect(result[:messages].first[:text]).to match(/\A(Bom dia|Boa tarde|Boa noite), Maria! São \d{2}:\d{2}\./)
    expect(result[:messages].map { |message| message[:text] }).to include('Que bom!')
    expect(result[:variables]['nota']).to eq('5 - Excelente')
    expect(ConversationFlowRun.count).to eq(0)
  end

  it 'greets by the account timezone, not the server clock' do
    # 12:29 UTC = 09:29 em São Paulo: o teste mostrava "Boa tarde".
    allow(Time).to receive(:current).and_return(Time.utc(2026, 12, 19, 12, 29))

    result = simulate(basic_flow, replies: ['5'], contact: { 'name' => 'Maria' })

    expect(result[:messages].first[:text]).to eq('Bom dia, Maria! São 09:29.')
  end

  it 'waits when there is no simulated reply left' do
    result = simulate(basic_flow, replies: [], contact: { 'name' => 'Maria' })

    expect(result[:status]).to eq('waiting')
    expect(result[:waiting_for_reply]).to be(true)
  end

  it 'stops on exit keyword: bot paused, human called' do
    result = simulate(basic_flow, replies: ['quero um humano'], contact: { 'name' => 'Maria' })

    expect(result[:status]).to eq('waiting')
    expect(result[:waiting_for_reply]).to be(false)
    expect(result[:waiting_for_human]).to be(true)
    expect(log_text(result)).to include('palavra de saída: bot pausado, humano chamado')
  end

  it 'accepts UI source/operator aliases and uid as ref' do
    flow = {
      'name' => 'Aliases',
      'steps' => [
        { 'uid' => 'u1', 'block_type' => 'condition', 'position' => 1,
          'config' => { 'source' => 'contact_custom_attribute', 'field' => 'plano', 'operator' => 'is_not_empty', 'value' => '' },
          'trueUid' => 'u2', 'falseUid' => 'u3' },
        { 'uid' => 'u2', 'block_type' => 'send_text', 'position' => 2, 'config' => { 'text' => 'tem plano', 'no_next' => true } },
        { 'uid' => 'u3', 'block_type' => 'send_text', 'position' => 3, 'config' => { 'text' => 'sem plano' } }
      ]
    }
    result = simulate(flow, contact: { 'custom_attributes' => { 'plano' => 'pro' } })

    expect(result[:messages].map { |message| message[:text] }).to eq(['tem plano'])
  end

  it 'runs read_json over variables and only logs webhook/AI/delay' do
    flow = {
      'name' => 'Misto',
      'steps' => [
        { 'ref' => 'a', 'block_type' => 'read_json', 'position' => 1,
          'config' => { 'source' => 'payload', 'path' => 'cliente.nome', 'target' => 'nome_json' } },
        { 'ref' => 'b', 'block_type' => 'delay', 'position' => 2, 'config' => { 'seconds' => 3600 } },
        { 'ref' => 'c', 'block_type' => 'send_webhook', 'position' => 3, 'config' => { 'url' => 'https://exemplo.com/hook' } },
        { 'ref' => 'd', 'block_type' => 'ai_agent', 'position' => 4, 'config' => { 'agent_name' => 'Capitão', 'prompt' => 'ajude' } }
      ]
    }
    result = simulate(flow, variables: { 'payload' => '{"cliente":{"nome":"Ana"}}' })

    expect(result[:status]).to eq('completed')
    expect(result[:variables]['nome_json']).to eq('Ana')
    expect(log_text(result)).to include('Delay de 3600s')
    expect(log_text(result)).to include('Webhook seria chamado')
    expect(log_text(result)).to include('seria chamado pelo Hub')
  end

  it 'only logs http_request/ai_extract/send_email, mappings save empty, ai_extract saves nothing' do
    flow = {
      'name' => 'Externos',
      'steps' => [
        { 'ref' => 'a', 'block_type' => 'http_request', 'position' => 1,
          'config' => { 'method' => 'post', 'url' => 'https://exemplo.com/api/{{contato.nome}}',
                        'mappings' => [{ 'field' => 'pedido_id', 'path' => 'id' }] } },
        { 'ref' => 'b', 'block_type' => 'ai_extract', 'position' => 2,
          'config' => { 'field' => 'cidade', 'instruction' => 'extraia a cidade' } },
        { 'ref' => 'c', 'block_type' => 'send_email', 'position' => 3,
          'config' => { 'to' => 'maria@exemplo.com', 'subject' => 'Sua proposta' } }
      ]
    }
    result = simulate(flow, variables: { 'cidade' => 'antes' }, contact: { 'name' => 'Maria' })

    expect(result[:status]).to eq('completed')
    expect(log_text(result)).to include('chamaria POST https://exemplo.com/api/Maria')
    expect(log_text(result)).to include('Mapeamento HTTP pedido_id (id) gravado vazio')
    expect(result[:variables]['pedido_id']).to eq('')
    expect(log_text(result)).to include('IA extrairia para {{cidade}}')
    expect(result[:variables]['cidade']).to eq('antes')
    expect(log_text(result)).to include('enviaria email para maria@exemplo.com assunto Sua proposta')
  end

  it 'read_json follows the UI/motor contract: source_variable is origin, field is destination' do
    flow = {
      'name' => 'Contrato',
      'steps' => [
        { 'ref' => 'a', 'block_type' => 'read_json', 'position' => 1,
          'config' => { 'source_variable' => 'payload', 'path' => 'cliente.nome', 'field' => 'nome_json' } },
        { 'ref' => 'b', 'block_type' => 'read_json', 'position' => 2,
          'config' => { 'source_variable' => 'payload', 'path' => 'cliente.inexistente', 'field' => 'nada' } }
      ]
    }
    result = simulate(flow, variables: { 'payload' => '{"cliente":{"nome":"Ana"}}', 'nome_json' => 'velho' })

    expect(result[:variables]['nome_json']).to eq('Ana')
    expect(result[:variables]).not_to have_key('nada')
    expect(log_text(result)).to include('não encontrado em {{payload}}')
  end

  it 'capture_input with phone validation asks again and consumes the next reply' do
    flow = {
      'name' => 'Telefone',
      'steps' => [
        { 'ref' => 'a', 'block_type' => 'capture_input', 'position' => 1,
          'config' => { 'field' => 'telefone', 'validation_type' => 'phone', 'max_attempts' => 3,
                        'validation_message' => 'Telefone incompleto, manda com DDD.' } },
        { 'ref' => 'b', 'block_type' => 'send_text', 'position' => 2, 'config' => { 'text' => 'Anotado: {{telefone}}' } }
      ]
    }
    result = simulate(flow, replies: ['123', '11 99999-0000'])

    expect(result[:status]).to eq('completed')
    expect(result[:variables]['telefone']).to eq('11 99999-0000')
    expect(result[:messages].map { |message| message[:text] }).to include('Telefone incompleto, manda com DDD.')
    expect(log_text(result)).to include('pedindo de novo (tentativa 1 de 3)')
  end

  it 'capture_input validation respects max_attempts and moves on without saving' do
    flow = {
      'name' => 'Email',
      'steps' => [
        { 'ref' => 'a', 'block_type' => 'capture_input', 'position' => 1,
          'config' => { 'field' => 'email', 'validation_type' => 'email', 'max_attempts' => 2 } },
        { 'ref' => 'b', 'block_type' => 'send_text', 'position' => 2, 'config' => { 'text' => 'seguimos' } }
      ]
    }
    result = simulate(flow, replies: ['não é email', 'também não', 'sobra'])

    expect(result[:status]).to eq('completed')
    expect(result[:variables]).not_to have_key('email')
    expect(log_text(result)).to include('tentativas esgotadas (2)')
    expect(result[:messages].map { |message| message[:text] }).to include('seguimos')
  end

  it 'capture_input validates number and real dates' do
    flow = {
      'name' => 'Número e data',
      'steps' => [
        { 'ref' => 'a', 'block_type' => 'capture_input', 'position' => 1,
          'config' => { 'field' => 'valor', 'validation_type' => 'number', 'max_attempts' => 2 } },
        { 'ref' => 'b', 'block_type' => 'capture_input', 'position' => 2,
          'config' => { 'field' => 'data', 'validation_type' => 'date', 'max_attempts' => 2 } }
      ]
    }
    result = simulate(flow, replies: ['muito', '1.234,56', '31/02/2026', '25/12/2026'])

    expect(result[:variables]['valor']).to eq('1.234,56')
    expect(result[:variables]['data']).to eq('25/12/2026')
  end

  it 'logs audience/schedule filters but keeps simulating' do
    flow = {
      'name' => 'Filtro', 'trigger_type' => 'message_received',
      'trigger_config' => {
        'audience' => { 'include_phones' => ['5511888888888'], 'assignee_mode' => 'specific' },
        'schedule' => { 'days' => [(Time.current.wday + 1) % 7], 'start' => '00:00', 'end' => '23:59' }
      },
      'steps' => [{ 'ref' => 'a', 'block_type' => 'send_text', 'position' => 1, 'config' => { 'text' => 'oi' } }]
    }
    result = simulate(flow, contact: { 'phone_number' => '+55 11 99999-0000' })

    expect(result[:status]).to eq('completed')
    expect(log_text(result)).to include('Filtro de público')
    expect(log_text(result)).to include('Filtro de atendente')
    expect(log_text(result)).to include('Janela de horário')
  end

  it 'fails visibly on loops instead of hanging' do
    flow = { 'name' => 'Loop',
             'steps' => [{ 'ref' => 'a', 'block_type' => 'send_text', 'position' => 1,
                           'config' => { 'text' => 'x' }, 'next_ref' => 'a' }] }
    result = simulate(flow)

    expect(result[:status]).to eq('failed')
    expect(log_text(result)).to include('Limite de 100')
  end

  it 'exposes button options and delay for the chat simulator window' do
    flow = { 'name' => 'Chat', 'steps' => [
      { 'ref' => 'a', 'block_type' => 'delay', 'position' => 1, 'config' => { 'seconds' => 3 }, 'next_ref' => 'b' },
      { 'ref' => 'b', 'block_type' => 'send_buttons', 'position' => 2,
        'config' => { 'text' => 'Etapa?', 'options' => %w[Teórica Prática] } }
    ] }
    result = simulate(flow)

    expect(result[:status]).to eq('waiting')
    expect(result[:waiting_options]).to eq(%w[Teórica Prática])
    expect(result[:messages].last[:options]).to eq(%w[Teórica Prática])
    expect(result[:messages].last[:delay_before]).to eq(3)
  end

  it 'raises InvalidInput for unknown blocks (controller answers 422)' do
    flow = { 'name' => 'X', 'steps' => [{ 'ref' => 'a', 'block_type' => 'nao_existe', 'position' => 1, 'config' => {} }] }

    expect { simulate(flow) }.to raise_error(ConversationFlows::PortableFlow::InvalidInput, /nao_existe/)
  end
end
