module AccountBackup
  # Gera o arquivo de backup da conta e guarda como anexo baixável.
  # Mantém os últimos RETENTION arquivos; os mais antigos são removidos
  # (são cópias de backup, nenhum dado da conta é apagado).
  class GenerateJob < ApplicationJob
    queue_as :low

    RETENTION = 10

    def perform(account_id)
      account = Account.find(account_id)
      json = Exporter.new(account).generate
      filename = "backup-#{account.name.parameterize}-#{Time.current.strftime('%Y%m%d-%H%M')}.json"
      account.account_backup_files.attach(io: StringIO.new(json), filename: filename, content_type: 'application/json')

      config = account.settings['account_backup'] || {}
      account.update!(settings: account.settings.merge(
        'account_backup' => config.merge('last_generated_at' => Time.current.iso8601, 'last_error' => nil)
      ))
      prune(account)
    rescue StandardError => e
      record_error(account_id, e)
      raise
    end

    private

    def prune(account)
      attachments = account.account_backup_files_attachments.order(created_at: :desc).offset(RETENTION)
      attachments.each(&:purge_later)
    end

    def record_error(account_id, error)
      account = Account.find_by(id: account_id)
      return unless account

      config = account.settings['account_backup'] || {}
      account.update!(settings: account.settings.merge(
        'account_backup' => config.merge('last_error' => error.message.to_s.truncate(300))
      ))
    rescue StandardError
      nil
    end
  end
end
