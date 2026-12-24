# Namespace aninhado (não compacto): carregar este arquivo define Kanban,
# sem depender de outro arquivo ter definido o módulo antes (sidekiq
# constantizava Kanban::TaskReminderJob e caía em uninitialized constant Kanban).
module Kanban
  class DealTaskMessageJob < ApplicationJob
    queue_as :scheduled_jobs

    # Envia as mensagens das tarefas de negócio cujo horário chegou. Roda a
    # cada 5 minutos pelo TriggerScheduledItemsJob, então o envio acontece no
    # horário marcado com poucos minutos de tolerância. Nunca levanta
    # exceção: uma falha de envio não pode quebrar o job.
    def perform
      Event.due_message_tasks.includes(deal: [:contact, :conversation, :assignee, :stage, :pipeline]).find_each do |event|
        deal = event.deal
        next if deal.blank? || !deal.open? || deal.conversation.blank?

        # O lock do negócio serializa execuções concorrentes do job para o
        # mesmo negócio; o reload + guarda abaixo evita enviar duas vezes.
        deal.with_lock do
          event.reload
          next if event.done? || event.scheduled_at.blank? || event.scheduled_at > Time.current

          Kanban::StageAutomationSender.new(deal).send_task_message(event)
        end
      end
    end
  end
end
