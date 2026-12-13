class Api::V1::Accounts::AccountBackupsController < Api::V1::Accounts::BaseController
  # Backup da conta + planilha de conversas: só administrador, porque o
  # arquivo reúne dados de todos os atendentes (o escopo por atribuição
  # das outras telas ainda não vale aqui).
  before_action :ensure_administrator

  def show
    render json: status_payload
  end

  def update
    config = backup_config.merge(
      'enabled' => ActiveModel::Type::Boolean.new.cast(params[:enabled]),
      'frequency' => %w[daily weekly].include?(params[:frequency]) ? params[:frequency] : 'daily'
    )
    Current.account.update!(settings: Current.account.settings.merge('account_backup' => config))
    render json: status_payload
  end

  def generate
    AccountBackup::GenerateJob.perform_later(Current.account.id)
    render json: status_payload.merge(generating: true)
  end

  def export_conversations
    filters = params.permit(:since, :until, :inbox_id, :assignee_id, :status).to_h
    AccountBackup::ConversationsExportJob.perform_later(Current.account.id, filters)
    render json: status_payload.merge(exporting_conversations: true)
  end

  def preview_restore
    render json: AccountBackup::Restorer.preview(restore_file_content)
  rescue AccountBackup::Restorer::InvalidBackup
    render json: { error: 'invalid_backup_file' }, status: :unprocessable_entity
  end

  def restore
    unless ActiveModel::Type::Boolean.new.cast(params[:confirm])
      return render json: { error: 'confirmation_required' }, status: :unprocessable_entity
    end

    result = AccountBackup::Restorer.new(Current.account, restore_file_content, user: Current.user).restore!
    render json: { result: result }
  rescue AccountBackup::Restorer::InvalidBackup
    render json: { error: 'invalid_backup_file' }, status: :unprocessable_entity
  end

  private

  def ensure_administrator
    raise Pundit::NotAuthorizedError unless Current.account_user&.administrator?
  end

  def backup_config
    Current.account.settings['account_backup'] || {}
  end

  def restore_file_content
    file = params[:file]
    raise AccountBackup::Restorer::InvalidBackup, 'missing' if file.blank?

    file.read
  end

  def status_payload
    last_backup = Current.account.account_backup_files_attachments.order(created_at: :desc).first
    conversations_export = Current.account.conversations_export_attachment
    {
      enabled: backup_config['enabled'] == true,
      frequency: backup_config['frequency'] || 'daily',
      last_generated_at: backup_config['last_generated_at'],
      last_error: backup_config['last_error'],
      last_backup: attachment_payload(last_backup),
      conversations_export: attachment_payload(conversations_export)
    }
  end

  def attachment_payload(attachment)
    return nil unless attachment

    {
      filename: attachment.blob.filename.to_s,
      byte_size: attachment.blob.byte_size,
      created_at: attachment.created_at.iso8601,
      download_url: Rails.application.routes.url_helpers.rails_blob_path(attachment.blob, disposition: 'attachment')
    }
  end
end
