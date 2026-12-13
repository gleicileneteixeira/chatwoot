# Roda a sincronização Google de todas as conexões (ou de uma só).
# Erro numa conexão fica gravado nela e aparece na tela, sem travar as outras.
class Google::SyncJob < ApplicationJob
  queue_as :scheduled_jobs

  def perform(connection_id = nil)
    scope = connection_id ? GoogleConnection.where(id: connection_id) : GoogleConnection.all
    scope.find_each do |connection|
      Google::SyncService.new(connection).perform
    rescue StandardError => e
      Rails.logger.error("[GoogleSync] connection=#{connection.id} #{e.class}: #{e.message}")
    end
  end
end
