class Api::V1::Accounts::AiRescueConfigsController < Api::V1::Accounts::BaseController
  before_action :current_account
  before_action :fetch_config, except: [:index, :create]
  before_action -> { check_authorization(AiRescueConfig) }

  def index
    configs = Current.account.ai_rescue_configs.includes(:inbox, :ai_knowledge_documents).order(:id)
    render json: { configs: configs.map { |config| config_json(config) },
                   inboxes: Current.account.inboxes.order(:name).map { |inbox| { id: inbox.id, name: inbox.name } } }
  end

  def create
    config = Current.account.ai_rescue_configs.create!(config_params)
    render json: config_json(config)
  end

  def update
    @config.update!(config_params)
    render json: config_json(@config)
  end

  def destroy
    @config.destroy!
    head :ok
  end

  def upload_document
    file = params[:file]
    return render json: { message: 'Selecione um arquivo' }, status: :unprocessable_entity if file.blank?

    document = @config.ai_knowledge_documents.new(
      account: Current.account, name: file.original_filename, source_type: 'upload'
    )
    document.file.attach(file)
    document.save!
    refresh(document)
  end

  def add_sheets
    document = @config.ai_knowledge_documents.create!(
      account: Current.account, name: params[:name].presence || 'Planilha do Sheets',
      source_type: 'sheets', source_url: params[:source_url]
    )
    refresh(document)
  end

  def refresh_document
    refresh(fetch_document)
  end

  def destroy_document
    fetch_document.destroy!
    head :ok
  end

  def logs
    logs = @config.ai_rescue_logs.includes(:conversation).order(created_at: :desc).limit(50)
    render json: { logs: logs.map do |log|
      { id: log.id, status: log.status, reason: log.reason, response: log.response,
        conversation_id: log.conversation.display_id, created_at: log.created_at }
    end }
  end

  private

  def refresh(document)
    document.refresh!
    render json: document_json(document)
  rescue StandardError => e
    render json: document_json(document.reload).merge(message: e.message), status: :unprocessable_entity
  end

  def fetch_config
    @config = Current.account.ai_rescue_configs.find(params[:id])
  end

  def fetch_document
    @config.ai_knowledge_documents.find(params[:document_id])
  end

  def config_params
    params.require(:ai_rescue_config).permit(
      :inbox_id, :enabled, :wait_minutes, :prompt, :strict_knowledge,
      :fallback_message, :history_limit, :consult_leads, :consult_deals
    )
  end

  def config_json(config)
    config.as_json(only: %i[id inbox_id enabled wait_minutes prompt strict_knowledge
                            fallback_message history_limit consult_leads consult_deals])
          .merge(inbox_name: config.inbox.name,
                 documents: config.ai_knowledge_documents.order(:id).map { |d| document_json(d) })
  end

  def document_json(document)
    { id: document.id, name: document.name, source_type: document.source_type,
      source_url: document.source_url, status: document.status, error: document.error,
      content_size: document.content.to_s.length }
  end
end
