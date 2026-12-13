class Api::V1::Accounts::Deals::EventsController < Api::V1::Accounts::BaseController
  before_action :current_account
  before_action :fetch_deal
  before_action :fetch_event, except: [:index, :create]
  before_action :check_authorization

  def index
    @events = @deal.events.order(scheduled_at: :asc, created_at: :desc)
    @events = @events.where(kind: params[:kind]) if params[:kind].present?
    @events = @events.to_do if params[:pending] == 'true'
  end

  def show; end

  def create
    @event = @deal.events.new(permitted_params)
    @event.account = Current.account
    @event.contact = @deal.contact if @event.contact.blank?
    @event.save!
  end

  def update
    previous_scheduled_at = @event.scheduled_at
    @event.update!(permitted_params)
    record_task_postponed(previous_scheduled_at)
    trigger_task_automations
  end

  def destroy
    @event.destroy!
    head :ok
  end

  private

  # Tarefa concluída muda a pontuação do negócio (regra "tarefa
  # concluída"); tarefa vencida dispara as regras de 'task_overdue'.
  # O job de hora em hora cobre o resto; aqui é só o reflexo imediato
  # de uma edição feita na tela. Nunca quebra a atualização da tarefa.
  def trigger_task_automations
    return unless @event.activity? && @deal.present?

    Kanban::LeadScorer.new(@deal).recalculate! if @event.saved_change_to_done_at?
    return unless @event.overdue?

    Kanban::PipelineAutomationRunner.new(
      deal: @deal, trigger: 'task_overdue',
      context: { event_id: @event.id, dedup_key: "task:#{@event.id}" }
    ).perform
  rescue StandardError => e
    ChatwootExceptionTracker.new(e, account: Current.account).capture_exception
  end

  # Adiar a tarefa (mudar o vencimento para depois) entra na linha do
  # tempo do negócio; editar título etc. não gera registro.
  def record_task_postponed(previous_scheduled_at)
    return unless @event.activity? && previous_scheduled_at.present? && @event.scheduled_at.present?
    return unless @event.scheduled_at > previous_scheduled_at

    @deal.events.create!(
      account: Current.account, contact: @deal.contact, kind: 'deal_task_postponed',
      title: I18n.t('deals.history.task_postponed', title: @event.title, default: @event.title),
      content: @event.scheduled_at.iso8601
    )
  rescue StandardError => e
    Rails.logger.error("[DealEvents] postponed record failed: #{e.message}")
  end

  def fetch_deal
    @deal = Current.account.deals.find(params[:deal_id])
  end

  def fetch_event
    @event = @deal.events.find(params[:id])
  end

  def permitted_params
    params.require(:event).permit(
      :kind, :title, :content, :scheduled_at, :done_at,
      :auto_done, :status, :contact_id, :done, :schedule_type,
      :message_content
    )
  end
end
