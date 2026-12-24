# Namespace aninhado (não compacto): carregar este arquivo define Kanban,
# sem depender de outro arquivo ter definido o módulo antes (sidekiq
# constantizava Kanban::TaskReminderJob e caía em uninitialized constant Kanban).
module Kanban
  class StageBulkMessageJob < ApplicationJob
    queue_as :scheduled_jobs

    # Disparo em massa para a coluna inteira: a mesma mensagem para os
    # contatos de todos os negócios abertos da etapa, com uma pausa de 5s
    # entre os envios. Uma falha num negócio não interrompe os demais.
    def perform(stage_id, account_id, sender_id, message)
      account = Account.find_by(id: account_id)
      stage = account&.stages&.find_by(id: stage_id)
      return if stage.nil? || message.blank?

      sender = User.find_by(id: sender_id)
      stage.deals.open.where.not(conversation_id: nil).find_each do |deal|
        begin
          Kanban::StageAutomationSender.new(deal).send_bulk_message(message, sender: sender)
        rescue StandardError => e
          ChatwootExceptionTracker.new(e, account: account).capture_exception
        end
        sleep(5)
      end
    end
  end
end
