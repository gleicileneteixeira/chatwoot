require 'rails_helper'

RSpec.describe ConversationFlows::ExecutorService do
  let(:account) { create(:account) }
  let(:conversation) { create(:conversation, account: account) }
  let(:flow) { ConversationFlow.create!(account: account, name: 'Fluxo blocos novos', trigger_type: 'message_received') }
  let(:sent) { [] }

  before do
    builder = instance_double(Messages::MessageBuilder)
    allow(builder).to receive(:perform) { true }
    allow(Messages::MessageBuilder).to receive(:new) do |_sender, _conversation, params|
      sent << params
      builder
    end
  end

  def add_step(block_type, position, config = {}, target_flow = flow)
    target_flow.steps.create!(block_type: block_type, position: position, config: config)
  end

  def run_flow(variables = {}, target_flow = flow, target_conversation = conversation)
    described_class.new(target_flow, target_conversation, variables: variables).start
    target_flow.runs.order(:created_at).last
  end

  def log_text(run)
    run.data['log'].map { |entry| entry['entry'] }.join("\n")
  end

  def stub_http(body, capture = {})
    result = SafeFetch::Result.new(tempfile: StringIO.new(body), filename: 'resposta', content_type: 'application/json')
    allow(SafeFetch).to receive(:fetch) do |url, **options, &block|
      capture[:url] = url
      capture[:options] = options
      block.call(result)
    end
  end

  describe 'bloco http_request' do
    it 'is a valid block type together with ai_extract and send_email' do
      expect(ConversationFlowStep::BLOCK_TYPES).to include('http_request', 'ai_extract', 'send_email')
    end

    it 'calls the API via SafeFetch, saves the body and applies the mappings' do
      capture = {}
      stub_http('{"cliente":{"nome":"Ana","limite":1500}}', capture)
      add_step('start', 1)
      add_step('http_request', 2,
               'method' => 'POST', 'url' => 'https://api.exemplo.com/consulta?doc={{documento}}',
               'headers' => '{"Authorization": "Bearer {{token}}"}', 'body' => '{"doc": "{{documento}}"}',
               'timeout_seconds' => 99, 'response_variable' => 'resposta_api',
               'mappings' => [{ 'path' => 'cliente.nome', 'field' => 'nome_cliente' },
                              { 'path' => 'cliente.inexistente', 'field' => 'nada' }])
      add_step('send_text', 3, 'text' => 'Cliente: {{nome_cliente}}')

      run = run_flow('documento' => '123', 'token' => 'segredo')

      expect(capture[:url]).to eq('https://api.exemplo.com/consulta?doc=123')
      expect(capture[:options][:method]).to eq(:post)
      expect(capture[:options][:headers]).to eq('Authorization' => 'Bearer segredo')
      expect(capture[:options][:body]).to eq('{"doc": "123"}')
      expect(capture[:options][:read_timeout]).to eq(99)
      expect(run.data['resposta_api']).to eq('{"cliente":{"nome":"Ana","limite":1500}}')
      expect(run.data['nome_cliente']).to eq('Ana')
      expect(run.data).not_to have_key('nada')
      expect(sent.map { |params| params[:content] }).to eq(['Cliente: Ana'])
      expect(log_text(run)).to include('Requisição HTTP POST api.exemplo.com: ok')
      expect(log_text(run)).to include('caminho "cliente.inexistente" não encontrado')
      expect(log_text(run)).not_to include('segredo')
      expect(run.status).to eq('completed')
    end

    it 'logs the HTTP status and keeps going on HTTP >= 400' do
      allow(SafeFetch).to receive(:fetch).and_raise(SafeFetch::HttpError, '404 Not Found')
      add_step('start', 1)
      add_step('http_request', 2, 'url' => 'https://api.exemplo.com/x', 'response_variable' => 'resposta_api')
      add_step('send_text', 3, 'text' => 'continua')

      run = run_flow

      expect(sent.map { |params| params[:content] }).to eq(['continua'])
      expect(run.status).to eq('completed')
      expect(log_text(run)).to include('servidor respondeu HTTP 404')
      expect(run.data).not_to have_key('resposta_api')
    end

    it 'logs timeout/connection errors and keeps going' do
      allow(SafeFetch).to receive(:fetch).and_raise(SafeFetch::FetchError, 'execution expired')
      add_step('start', 1)
      add_step('http_request', 2, 'url' => 'https://api.exemplo.com/lento')
      add_step('send_text', 3, 'text' => 'continua')

      run = run_flow

      expect(run.status).to eq('completed')
      expect(log_text(run)).to include('falhou (timeout/conexão: execution expired)')
    end

    it 'accepts headers as one "Nome: valor" line each (UI format) and caps the timeout at 120' do
      capture = {}
      stub_http('{"ok":true}', capture)
      add_step('start', 1)
      add_step('http_request', 2,
               'url' => 'https://api.exemplo.com/x', 'timeout_seconds' => 999,
               'headers' => "Authorization: Bearer {{token}}\nContent-Type: application/json\n\nX-Origem: fluxo")

      run = run_flow('token' => 'segredo')

      expect(capture[:options][:headers]).to eq('Authorization' => 'Bearer segredo',
                                                 'Content-Type' => 'application/json', 'X-Origem' => 'fluxo')
      expect(capture[:options][:read_timeout]).to eq(120)
      expect(log_text(run)).not_to include('segredo')
      expect(run.status).to eq('completed')
    end

    it 'does not call the API with invalid headers and logs it' do
      expect(SafeFetch).not_to receive(:fetch)
      add_step('start', 1)
      add_step('http_request', 2, 'url' => 'https://api.exemplo.com/x', 'headers' => 'linha sem dois pontos')
      add_step('send_text', 3, 'text' => 'continua')

      run = run_flow

      expect(run.status).to eq('completed')
      expect(log_text(run)).to include('cabeçalhos (headers) inválidos')
    end

    %w[PUT PATCH].each do |http_method|
      it "sends #{http_method} with line headers, JSON body with variables and saves response + mappings" do
        capture = {}
        stub_http('{"ok":true,"id":7}', capture)
        add_step('start', 1)
        add_step('http_request', 2,
                 'method' => http_method, 'url' => 'https://api.exemplo.com/clientes/{{id}}',
                 'headers' => "Authorization: Bearer {{token}}\nContent-Type: application/json",
                 'body' => '{"nome": "{{nome}}"}', 'response_variable' => 'resposta_api',
                 'mappings' => [{ 'path' => 'id', 'field' => 'id_salvo' }])

        run = run_flow('id' => '42', 'token' => 'segredo', 'nome' => 'Ana')

        expect(capture[:url]).to eq('https://api.exemplo.com/clientes/42')
        expect(capture[:options][:method]).to eq(http_method.downcase.to_sym)
        expect(capture[:options][:headers]).to eq('Authorization' => 'Bearer segredo',
                                                   'Content-Type' => 'application/json')
        expect(capture[:options][:body]).to eq('{"nome": "Ana"}')
        expect(run.data['resposta_api']).to eq('{"ok":true,"id":7}')
        expect(run.data['id_salvo']).to eq('7')
        expect(log_text(run)).to include("Requisição HTTP #{http_method} api.exemplo.com: ok")
        expect(log_text(run)).not_to include('segredo')
        expect(run.status).to eq('completed')
      end
    end

    it 'sends DELETE (lowercase config) with JSON headers and body when one is configured' do
      capture = {}
      stub_http('{"removido":true}', capture)
      add_step('start', 1)
      add_step('http_request', 2,
               'method' => 'delete', 'url' => 'https://api.exemplo.com/clientes/{{id}}',
               'headers' => '{"Authorization": "Bearer {{token}}"}', 'body' => '{"motivo": "{{motivo}}"}',
               'response_variable' => 'resposta_api',
               'mappings' => [{ 'path' => 'removido', 'field' => 'foi_removido' }])

      run = run_flow('id' => '42', 'token' => 'segredo', 'motivo' => 'duplicado')

      expect(capture[:options][:method]).to eq(:delete)
      expect(capture[:options][:headers]).to eq('Authorization' => 'Bearer segredo')
      expect(capture[:options][:body]).to eq('{"motivo": "duplicado"}')
      expect(run.data['resposta_api']).to eq('{"removido":true}')
      expect(run.data['foi_removido']).to eq('true')
      expect(log_text(run)).to include('Requisição HTTP DELETE api.exemplo.com: ok')
      expect(log_text(run)).not_to include('segredo')
      expect(run.status).to eq('completed')
    end

    it 'sends DELETE without body when none is configured' do
      capture = {}
      stub_http('{"ok":true}', capture)
      add_step('start', 1)
      add_step('http_request', 2, 'method' => 'DELETE', 'url' => 'https://api.exemplo.com/clientes/42')

      run = run_flow

      expect(capture[:options][:method]).to eq(:delete)
      expect(capture[:options][:body]).to be_nil
      expect(run.status).to eq('completed')
    end

    it 'never sends a body on GET, even when one is configured' do
      capture = {}
      stub_http('{"ok":true}', capture)
      add_step('start', 1)
      add_step('http_request', 2, 'method' => 'GET', 'url' => 'https://api.exemplo.com/x', 'body' => '{"a": 1}')

      run = run_flow

      expect(capture[:options][:method]).to eq(:get)
      expect(capture[:options][:body]).to be_nil
      expect(run.status).to eq('completed')
    end

    it 'does not call the API with an unsupported method, logs it visibly and keeps going' do
      expect(SafeFetch).not_to receive(:fetch)
      add_step('start', 1)
      add_step('http_request', 2, 'method' => 'OPTIONS', 'url' => 'https://api.exemplo.com/x')
      add_step('send_text', 3, 'text' => 'continua')

      run = run_flow

      expect(sent.map { |params| params[:content] }).to eq(['continua'])
      expect(run.status).to eq('completed')
      expect(log_text(run)).to include('método "OPTIONS" não suportado (use GET, POST, PUT, PATCH ou DELETE); chamada não feita.')
    end
  end

  describe 'captura validada' do
    def capture_run(config)
      add_step('start', 1)
      add_step('capture_input', 2, config)
      add_step('send_text', 3, 'text' => 'recebido: {{valor}}')
      run_flow
    end

    it 'rejects an invalid phone, sends the validation message and keeps waiting' do
      run = capture_run('field' => 'valor', 'validation_type' => 'phone',
                        'validation_message' => 'Telefone errado, tenta de novo')
      expect(run.status).to eq('waiting')
      sent.clear

      described_class.new(flow, conversation, run: run).resume('123')

      expect(run.reload.status).to eq('waiting')
      expect(sent.map { |params| params[:content] }).to eq(['Telefone errado, tenta de novo'])
      expect(run.data).not_to have_key('valor')
      expect(log_text(run)).to include('Validação (phone): resposta inválida (tentativa 1 de 3)')

      described_class.new(flow, conversation, run: run).resume('(11) 99999-0000')

      expect(run.reload.status).to eq('completed')
      expect(run.data['valor']).to eq('+5511999990000')
      expect(sent.map { |params| params[:content] }).to include('recebido: +5511999990000')
    end

    it 'sends the default message and follows the flow after max_attempts' do
      run = capture_run('field' => 'valor', 'validation_type' => 'phone', 'max_attempts' => 2)
      sent.clear

      described_class.new(flow, conversation, run: run).resume('abc')
      expect(run.reload.status).to eq('waiting')
      expect(sent.map { |params| params[:content] }.join).to include('telefone não parece válido')

      described_class.new(flow, conversation, run: run).resume('sem telefone')
      expect(run.reload.status).to eq('completed')
      expect(run.data['valor']).to eq('sem telefone')
      expect(log_text(run)).to include('limite atingido; fluxo segue com a última resposta')
    end

    it 'validates and normalizes email' do
      email_run = capture_run('field' => 'valor', 'validation_type' => 'email')
      described_class.new(flow, conversation, run: email_run).resume('  Ana@Exemplo.COM ')
      expect(email_run.reload.data['valor']).to eq('ana@exemplo.com')
    end

    it 'rejects an invalid date like 31/02 and accepts DD/MM/AAAA normalized to ISO' do
      run = capture_run('field' => 'valor', 'validation_type' => 'date')
      described_class.new(flow, conversation, run: run).resume('31/02/2026')
      expect(run.reload.status).to eq('waiting')

      described_class.new(flow, conversation, run: run).resume('25/12/2026')
      expect(run.reload.status).to eq('completed')
      expect(run.data['valor']).to eq('2026-12-25')
    end

    it 'accepts a number with thousand dots and comma decimal' do
      run = capture_run('field' => 'valor', 'validation_type' => 'number')
      described_class.new(flow, conversation, run: run).resume('1.234,56')
      expect(run.reload.data['valor']).to eq('1234.56')
    end

    it 'keeps old captures intact without validation_type' do
      run = capture_run('field' => 'valor')
      described_class.new(flow, conversation, run: run).resume('qualquer coisa')
      expect(run.reload.status).to eq('completed')
      expect(run.data['valor']).to eq('qualquer coisa')
    end
  end

  describe 'bloco ai_extract' do
    before { allow(AiHub::Router).to receive(:available?).and_return(true) }

    it 'extracts the value via the Hub and logs the confidence without the value' do
      allow(AiHub::Router).to receive(:chat)
        .and_return({ message: '{"value": "123.456.789-00", "confidence": 0.92}', model: 'modelo-x' })
      add_step('start', 1)
      add_step('ai_extract', 2, 'instruction' => 'Extraia o CPF', 'field' => 'cpf')
      add_step('send_text', 3, 'text' => 'CPF recebido')

      run = run_flow('last_reply' => 'meu cpf é 123.456.789-00, obrigado')

      expect(run.data['cpf']).to eq('123.456.789-00')
      expect(log_text(run)).to include('dado salvo em {{cpf}} (confiança 0.92)')
      expect(log_text(run)).not_to include('123.456.789-00')
      expect(run.status).to eq('completed')
    end

    it 'logs and keeps going without writing the field when the Hub is unavailable' do
      allow(AiHub::Router).to receive(:available?).and_return(false)
      add_step('start', 1)
      add_step('ai_extract', 2, 'instruction' => 'Extraia o CPF', 'field' => 'cpf')
      add_step('send_text', 3, 'text' => 'continua')

      run = run_flow('last_reply' => 'meu cpf é 123')

      expect(run.data).not_to have_key('cpf')
      expect(log_text(run)).to include('Hub de IA sem chave configurada')
      expect(sent.map { |params| params[:content] }).to eq(['continua'])
    end

    it 'logs and keeps going on invalid JSON or value not found' do
      allow(AiHub::Router).to receive(:chat).and_return({ message: 'não achei nada' })
      add_step('start', 1)
      add_step('ai_extract', 2, 'instruction' => 'Extraia o nome', 'field' => 'nome')
      add_step('send_text', 3, 'text' => 'continua')

      run = run_flow('last_reply' => 'oi')

      expect(run.data).not_to have_key('nome')
      expect(log_text(run)).to include('resposta da IA não é JSON válido')
      expect(run.status).to eq('completed')
    end
  end

  describe 'bloco send_email' do
    def stub_mailer(capture)
      delivery = instance_double(ActionMailer::MessageDelivery)
      allow(delivery).to receive(:deliver_later)
      mailer = instance_double(ConversationFlowMailer)
      allow(mailer).to receive(:flow_email) do |**args|
        capture.merge!(args)
        delivery
      end
      allow(ConversationFlowMailer).to receive(:with).and_return(mailer)
    end

    it 'enqueues the email with interpolated variables' do
      capture = {}
      stub_mailer(capture)
      conversation.contact.update!(name: 'Ana Souza', email: 'ana@exemplo.com')
      add_step('start', 1)
      add_step('send_email', 2, 'to' => 'equipe@exemplo.com, {{contato.email}}',
                                'subject' => 'Lead {{contato.nome}}', 'body' => "Olá,\n{{contato.nome}} respondeu: {{resposta}}")
      add_step('send_text', 3, 'text' => 'continua')

      run = nil
      with_modified_env SMTP_ADDRESS: 'smtp.exemplo.com' do
        run = run_flow('resposta' => 'quero simular')
      end

      expect(capture[:to]).to eq(['equipe@exemplo.com', 'ana@exemplo.com'])
      expect(capture[:subject]).to eq('Lead Ana Souza')
      expect(capture[:body]).to include('Ana Souza respondeu: quero simular')
      expect(log_text(run)).to include('Email enfileirado para equipe@exemplo.com, ana@exemplo.com')
      expect(run.status).to eq('completed')
    end

    it 'logs and keeps going with an invalid recipient or without SMTP' do
      expect(ConversationFlowMailer).not_to receive(:with)
      add_step('start', 1)
      add_step('send_email', 2, 'to' => 'não-é-email', 'subject' => 'Oi', 'body' => 'corpo')
      add_step('send_text', 3, 'text' => 'continua')

      run = run_flow

      expect(log_text(run)).to include('destinatário não configurado ou inválido')
      expect(run.status).to eq('completed')
    end

    it 'logs when SMTP is not configured instead of pretending it sent' do
      expect(ConversationFlowMailer).not_to receive(:with)
      add_step('start', 1)
      add_step('send_email', 2, 'to' => 'equipe@exemplo.com', 'subject' => 'Oi', 'body' => 'corpo')

      run = nil
      with_modified_env SMTP_ADDRESS: nil do
        run = run_flow
      end

      expect(log_text(run)).to include('SMTP não configurado')
      expect(run.status).to eq('completed')
    end
  end
end
