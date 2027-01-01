class Api::V1::Accounts::AiHubCredentialsController < Api::V1::Accounts::BaseController
  # Chaves de criptografia presentes mas inválidas (formato/tamanho errado)
  # só aparecem na hora de cifrar a chave — sem este resgate virava 500 e a
  # tela mostrava só "Erro de conexão", sem dizer a causa.
  rescue_from ActiveRecord::Encryption::Errors::Encryption, with: :render_encryption_misconfigured

  before_action :current_account
  before_action :fetch_credential, except: [:index, :create, :update_settings]
  before_action -> { check_authorization(AiHub::Credential) }

  def index
    @credentials = Current.account.ai_hub_credentials.includes(:models).order(:provider, :label)
    @encryption_configured = Chatwoot.encryption_configured?
    @free_only = Current.account.ai_hub_free_only?
  end

  # Bolinha "Somente IAs gratuitas" da conta inteira.
  def update_settings
    Current.account.update!(ai_hub_free_only: ActiveModel::Type::Boolean.new.cast(params[:free_only]))
    render json: { free_only: Current.account.ai_hub_free_only? }
  end

  def show; end

  # Ao salvar, a chave é validada via GET /models e os modelos já são
  # descobertos — sem a usuária precisar configurar mais nada. Chave inválida
  # (401) não salva; erro de rede salva com status 'error' (a chave pode estar
  # certa; a descoberta pode ser repetida depois na tela).
  def create
    return render_encryption_required unless Chatwoot.encryption_configured?

    @credential = Current.account.ai_hub_credentials.new(credential_params)
    fetch = AiHub::ModelDiscoveryService.new(@credential).fetch_models
    return render_invalid_key if fetch[:status] == :invalid

    @credential.status = fetch[:status] == :ok ? 'ok' : 'error'
    @credential.last_error = fetch[:error] if fetch[:status] == :error
    @credential.last_validated_at = Time.current if fetch[:status] == :ok
    @credential.save!
    @discovery = sync_models(fetch) if fetch[:status] == :ok
  end

  def update
    key_changed = credential_params[:api_key].present?
    @credential.assign_attributes(credential_params)

    if key_changed
      return render_encryption_required unless Chatwoot.encryption_configured?

      fetch = AiHub::ModelDiscoveryService.new(@credential).fetch_models
      return render_invalid_key if fetch[:status] == :invalid

      @credential.status = fetch[:status] == :ok ? 'ok' : 'error'
      @credential.last_error = fetch[:status] == :error ? fetch[:error] : nil
      @credential.last_validated_at = Time.current if fetch[:status] == :ok
    end

    @credential.save!
    return unless key_changed && fetch[:status] == :ok

    @discovery = sync_models(fetch)
  end

  def destroy
    @credential.destroy!
    head :ok
  end

  def test_connection
    fetch = AiHub::ModelDiscoveryService.new(@credential).fetch_models
    if fetch[:status] == :invalid
      @credential.update!(status: 'invalid', last_error: 'Chave inválida. Confira a chave e tente de novo.')
    elsif fetch[:status] == :error
      @credential.update!(status: 'error', last_error: fetch[:error])
    else
      @credential.update!(status: 'ok', last_validated_at: Time.current, last_error: nil)
    end
    render json: {
      status: @credential.status,
      models_count: fetch[:status] == :ok ? fetch[:data].size : 0,
      error: @credential.last_error
    }
  end

  def discover_models
    @discovery = AiHub::ModelDiscoveryService.new(@credential).perform
    render json: {
      status: @credential.status, discovered: @discovery[:discovered],
      free: @discovery[:free], error: @discovery[:error]
    }
  end

  private

  def fetch_credential
    @credential = Current.account.ai_hub_credentials.find(params[:id])
  end

  def credential_params
    params.require(:ai_hub_credential).permit(
      :provider, :label, :base_url, :api_key, :enabled,
      :free_provider, :default_context_window
    )
  end

  # A credencial já salvou; se gravar o catálogo falhar, a tela recebe a
  # chave salva + o erro da descoberta, em vez de um 500 que faz parecer
  # que nada salvou. A descoberta pode ser repetida pelo botão na tela.
  def sync_models(fetch)
    AiHub::ModelDiscoveryService.new(@credential).sync!(fetch[:data])
  rescue StandardError => e
    Rails.logger.error("[ai-hub-discovery] sync failed: #{e.class}: #{e.message}")
    { status: :error, discovered: 0, free: 0, error: e.message.to_s.truncate(255) }
  end

  def render_encryption_required
    render json: { message: 'Active Record encryption is not configured', code: 'encryption_required' },
           status: :unprocessable_entity
  end

  def render_encryption_misconfigured(exception)
    Rails.logger.error("[ai-hub] encryption misconfigured: #{exception.class}: #{exception.message}")
    render json: { message: 'Active Record encryption keys are invalid', code: 'encryption_misconfigured' },
           status: :unprocessable_entity
  end

  def render_invalid_key
    render json: { message: 'Chave inválida. Confira a chave e tente de novo.', code: 'invalid_key' }, status: :unprocessable_entity
  end
end
