# == Schema Information
#
# Table name: events
#
#  id           :bigint           not null, primary key
#  auto_done    :boolean          default(FALSE), not null
#  content      :text
#  done_at      :datetime
#  kind         :string           default("note"), not null
#  scheduled_at :datetime
#  status       :integer
#  title        :string           default(""), not null
#  created_at   :datetime         not null
#  updated_at   :datetime         not null
#  account_id   :bigint           not null
#  contact_id   :bigint           not null
#  deal_id      :bigint
#
# Indexes
#
#  index_events_on_contact_id_and_scheduled_at  (contact_id,scheduled_at)
#  index_events_on_deal_id_and_scheduled_at     (deal_id,scheduled_at)
#
class Event < ApplicationRecord
  DEAL_UPDATE_KINDS = %w[deal_stage_change deal_opened deal_won deal_lost deal_reopened].freeze

  belongs_to :account
  belongs_to :deal, optional: true, touch: true
  belongs_to :contact

  validates :kind, presence: true
  validates :title, presence: true
  validates :message_content, presence: true, if: -> { kind == 'activity' && message? }
  validates :scheduled_at, presence: true, if: -> { kind == 'activity' && message? }
  validate :records_belong_to_account

  before_save :reset_reminded_at_on_reschedule
  after_create_commit :dispatch_deal_task_created_webhook
  after_update_commit :dispatch_deal_task_completed_webhook

  enum kind: {
    note: 'note',
    activity: 'activity',
    deal_stage_change: 'deal_stage_change',
    deal_opened: 'deal_opened',
    deal_won: 'deal_won',
    deal_lost: 'deal_lost',
    deal_reopened: 'deal_reopened',
    notification_move: 'notification_move',
    notification_reminder: 'notification_reminder',
    notification_task_message: 'notification_task_message',
    # Mensagem enviada por uma regra de automação do funil.
    notification_automation: 'notification_automation',
    # Registro de uma regra de automação executada no negócio.
    automation_run: 'automation_run',
    # Registros da linha do tempo do negócio.
    deal_task_postponed: 'deal_task_postponed',
    deal_product_added: 'deal_product_added',
    deal_product_removed: 'deal_product_removed'
  }

  # Tipo do agendamento de uma tarefa: só avisar (lembrete) ou enviar uma
  # mensagem para a conversa do contato na data/hora marcada.
  enum schedule_type: { reminder: 'reminder', message: 'message' }

  enum status: { sent: 0, delivered: 1, read: 2, failed: 3 }

  scope :to_do, -> { where(done_at: nil).order(:scheduled_at) }
  scope :planned, -> { to_do.where(auto_done: false).where.not(scheduled_at: nil).order(:scheduled_at) }
  scope :planned_overdue, -> { planned.where('scheduled_at < ?', Time.current) }
  scope :planned_without_date, -> { to_do.where(auto_done: false, scheduled_at: nil) }
  scope :done, -> { where.not(done_at: nil).order(done_at: :desc) }
  # Tarefas de envio de mensagem cujo horário chegou e ainda não foram
  # concluídas — o job de envio marca como concluída ao enviar.
  scope :due_message_tasks, -> {
    where(kind: 'activity', schedule_type: 'message', done_at: nil)
      .where.not(scheduled_at: nil)
      .where('scheduled_at <= ?', Time.current)
  }
  # Tarefas de lembrete vencidas e ainda não avisadas — o job de aviso marca
  # reminded_at ao enviar. A janela de 24h é a trava anti-despejo do job.
  scope :due_reminder_tasks, -> {
    where(kind: 'activity', schedule_type: 'reminder', done_at: nil, reminded_at: nil)
      .where(scheduled_at: 24.hours.ago..Time.current)
  }

  def done?
    done_at.present?
  end

  def done=(value)
    value_boolean = ActiveRecord::Type::Boolean.new.cast(value)
    return if value_boolean == done?

    self.done_at = value_boolean ? Time.current : nil
  end

  def overdue?
    !done? && scheduled_at.present? && Time.current > scheduled_at
  end

  def due_today?
    !done? && scheduled_at.present? && scheduled_at.to_date == Time.current.to_date
  end

  private

  # Adiar/reagendar a tarefa zera o aviso já enviado, para ela avisar de
  # novo no novo prazo.
  def reset_reminded_at_on_reschedule
    self.reminded_at = nil if will_save_change_to_scheduled_at? && reminded_at.present?
  end

  # Webhooks de tarefa do negócio: só tarefa de verdade (kind activity
  # vinculada a um negócio); registros de histórico/notificação não avisam.
  def deal_task?
    kind == 'activity' && deal_id.present?
  end

  def dispatch_deal_task_created_webhook
    dispatch_deal_task_webhook(Events::Types::DEAL_TASK_CREATED) if deal_task?
  end

  def dispatch_deal_task_completed_webhook
    return unless deal_task? && saved_change_to_done_at? && done?

    dispatch_deal_task_webhook(Events::Types::DEAL_TASK_COMPLETED)
  end

  def dispatch_deal_task_webhook(event_name)
    return if Deal.webhooks_suppressed?

    Rails.configuration.dispatcher.dispatch(event_name, Time.zone.now, deal: deal, task: self)
  rescue StandardError => e
    ChatwootExceptionTracker.new(e, account: account).capture_exception
  end

  def records_belong_to_account
    [deal, contact].compact.each do |record|
      next if record.account_id == account_id

      errors.add(:base, 'all records must belong to the account')
      break
    end
  end
end
