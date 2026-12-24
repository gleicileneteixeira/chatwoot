# Namespace aninhado (não compacto): carregar este arquivo define Kanban,
# sem depender de outro arquivo ter definido o módulo antes (sidekiq
# constantizava Kanban::TaskReminderJob e caía em uninitialized constant Kanban).
module Kanban
  class TaskReminderJob < ApplicationJob
    queue_as :scheduled_jobs

    # Janela do aviso: tarefa vencida há mais de 24h não gera push. É a trava
    # anti-despejo — na primeira execução (e se o job ficar parado), as tarefas
    # atrasadas antigas são marcadas como já avisadas em silêncio, em vez de
    # despejar dezenas de notificações de uma vez.
    REMINDER_WINDOW = 24.hours

    # Avisa (push) o responsável quando uma tarefa de lembrete vence. Roda a
    # cada 5 minutos pelo TriggerScheduledItemsJob, junto do envio das
    # tarefas de mensagem.
    def perform
      mark_stale_reminders_as_notified

      Event.due_reminder_tasks.includes(:contact, deal: %i[assignee creator conversation]).find_each do |event|
        notify(event)
      end

      notify_due_soon_tasks
      notify_overdue_tasks
      notify_stale_leads_and_deals
    end

    private

    # Agendamento vencendo na próxima hora: aviso do sistema uma vez só
    # (dedupe por tarefa no serviço), com nome da pessoa e observação.
    def notify_due_soon_tasks
      Event.planned.where(scheduled_at: Time.current..1.hour.from_now)
           .includes(:contact, deal: %i[assignee creator conversation]).find_each do |event|
        next if event.deal.present? && !event.deal.open?

        SystemNotificationService.task_due(event, overdue: false)
      end
    end

    # Agendamento vencido (janela de 24h anti-despejo): cobre também tarefa
    # de mensagem e lembrete antigo sem reminded_at; dedupe evita repetir.
    def notify_overdue_tasks
      Event.planned.where(scheduled_at: REMINDER_WINDOW.ago...Time.current)
           .includes(:contact, deal: %i[assignee creator conversation]).find_each do |event|
        next if event.deal.present? && !event.deal.open?

        SystemNotificationService.task_due(event, overdue: true)
      end
    end

    # Lead/card parado: varre por conta com os tempos configurados
    # (padrão lead 24h, negócio 3 dias). Lote limitado por execução e
    # dedupe de 24h no serviço: nada de despejo nem apito toda hora.
    STALE_BATCH = 50

    def notify_stale_leads_and_deals
      Account.find_each do |account|
        settings = SystemNotificationService.stale_settings(account)
        if settings['lead_enabled']
          hours = [[settings['lead_hours'].to_i, 1].max, 720].min
          account.conversations.open.where(last_activity_at: ...hours.hours.ago)
                 .includes(:contact, :inbox, :assignee).limit(STALE_BATCH).find_each do |conversation|
            SystemNotificationService.lead_stale(conversation, hours)
          end
        end
        next unless settings['deal_enabled']

        days = [[settings['deal_days'].to_i, 1].max, 90].min
        account.deals.open.where(updated_at: ...days.days.ago)
               .includes(:contact, :stage, :assignee, :creator, :conversation).limit(STALE_BATCH).find_each do |deal|
          SystemNotificationService.deal_stale(deal, days)
        end
      end
    rescue StandardError => e
      Rails.logger.error "Stale alert scan failed: #{e.class} - #{e.message}"
    end

    def mark_stale_reminders_as_notified
      Event.where(kind: 'activity', schedule_type: 'reminder', done_at: nil, reminded_at: nil)
           .where(scheduled_at: ...REMINDER_WINDOW.ago)
           .update_all(reminded_at: Time.current) # rubocop:disable Rails/SkipsModelValidations
    end

    def notify(event)
      # Trava por linha: execuções concorrentes do job não avisam duas vezes.
      event.with_lock do
        event.reload
        return if event.done? || event.reminded_at.present?
        return if event.scheduled_at.blank? || event.scheduled_at > Time.current

        # Negócio ganho/perdido não gera aviso; só marca como avisado.
        if event.deal.blank? || event.deal.open?
          # Aviso do sistema no sino (push + favicon), 1 por agendamento.
          SystemNotificationService.task_due(event, overdue: true)
          ConversationFlows::TriggerService.deal_task_overdue(event) if event.deal&.open?
        end
        event.update!(reminded_at: Time.current)
      end
    rescue StandardError => e
      Rails.logger.error "Task reminder failed for event #{event.id}: #{e.class} - #{e.message}"
    end
  end
end
