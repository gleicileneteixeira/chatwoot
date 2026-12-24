# Namespace aninhado (não compacto): carregar este arquivo define Kanban,
# sem depender de outro arquivo ter definido o módulo antes (sidekiq
# constantizava Kanban::TaskReminderJob e caía em uninitialized constant Kanban).
module Kanban
  class StageReminderJob < ApplicationJob
    queue_as :scheduled_jobs

    def perform
      StageAutomation.where(reminder_enabled: true).includes(stage: :deals).find_each do |automation|
        send_due_reminders(automation)
      end
    end

    private

    def send_due_reminders(automation)
      interval = automation.interval_in_seconds
      return if interval.blank?

      automation.stage.deals.open.find_each do |deal|
        deal.with_lock do
          next unless reminder_due?(automation, deal, interval)

          Kanban::StageAutomationSender.new(deal).send_reminder(automation)
        end
      end
    end

    # Devido quando nunca enviou e já passou o intervalo desde que o negócio
    # entrou na etapa, ou quando passou o intervalo desde o último envio.
    # Ao sair da etapa ou fechar/ganhar/perder, o lembrete para: o negócio não
    # está mais aberto na etapa.
    def reminder_due?(automation, deal, interval)
      return false if deal.conversation.blank?

      last_sent_at = StageReminderDelivery.where(deal: deal, stage: automation.stage)
                                          .order(sent_at: :desc).pick(:sent_at)
      last_sent_at ||= last_stage_entry_at(deal)
      last_sent_at.nil? || last_sent_at <= interval.ago
    end

    def last_stage_entry_at(deal)
      deal.events.where(kind: 'deal_stage_change').order(created_at: :desc).pick(:created_at) || deal.created_at
    end
  end
end
