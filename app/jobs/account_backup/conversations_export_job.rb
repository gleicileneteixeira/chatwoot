module AccountBackup
  # Gera a planilha de conversas em segundo plano e guarda como anexo
  # baixável da conta (a tela baixa quando ficar pronta, sem travar).
  class ConversationsExportJob < ApplicationJob
    queue_as :low

    def perform(account_id, filters = {})
      account = Account.find(account_id)
      csv = ConversationsCsvExporter.new(account, filters).generate
      filename = "conversas-#{Time.current.strftime('%Y%m%d-%H%M')}.csv"
      account.conversations_export.attach(io: StringIO.new(csv), filename: filename, content_type: 'text/csv')
    end
  end
end
