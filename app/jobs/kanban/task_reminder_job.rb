class Kanban::TaskReminderJob < ApplicationJob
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
  end

  private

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
        Kanban::TaskReminderPushService.new(event: event).perform
        ConversationFlows::TriggerService.deal_task_overdue(event) if event.deal&.open?
      end
      event.update!(reminded_at: Time.current)
    end
  rescue StandardError => e
    Rails.logger.error "Task reminder failed for event #{event.id}: #{e.class} - #{e.message}"
  end
end
