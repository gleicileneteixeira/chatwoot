# Linha do tempo única de UM negócio: nota, tarefa, mensagem da conversa
# vinculada, produto, mudança de etapa/status e criação, numa lista só.
# Regra da usuária: nunca mistura negócio A com negócio B, mesmo sendo do
# mesmo cliente — tudo aqui é escopado pelo deal, e mensagem só vem da
# conversa vinculada a este negócio (deal.conversation_id), nunca de
# outra conversa do mesmo contato.
class Kanban::DealTimeline
  HISTORY_KINDS = %w[
    deal_stage_change deal_opened deal_won deal_lost deal_reopened
    deal_task_postponed deal_product_added deal_product_removed
    notification_move notification_reminder notification_task_message
    notification_automation automation_run
  ].freeze

  def initialize(deal:, limit: 50, before: nil)
    @deal = deal
    @limit = limit.to_i.clamp(1, 100)
    @before = before.present? ? Time.zone.parse(before.to_s) : nil
  end

  def perform
    entries = (note_entries + task_entries + history_entries + message_entries + creation_entry)
              .sort_by { |entry| entry[:occurred_at] }
              .reverse
    {
      entries: entries.first(@limit),
      has_more: entries.size > @limit,
      next_before: entries[@limit - 1]&.dig(:occurred_at)&.iso8601
    }
  end

  private

  attr_reader :deal, :limit, :before

  def scoped(relation, column)
    relation = relation.where("#{column} < ?", before) if before
    relation.order(column => :desc).limit(limit + 1)
  end

  def note_entries
    scoped(deal.deal_notes.includes(:user).with_attached_attachments, 'deal_notes.created_at').map do |note|
      {
        id: "note-#{note.id}", type: 'note', occurred_at: note.created_at,
        title: nil, body: note.body, actor_name: note.user&.name,
        attachments: note.attachments.map { |file| attachment_data(file) }
      }
    end
  end

  def task_entries
    tasks = deal.events.where(kind: 'activity')
    created = scoped(tasks, 'events.created_at').map do |task|
      task_entry(task, 'task_created', task.created_at)
    end
    completed = scoped(tasks.where.not(done_at: nil), 'events.done_at').map do |task|
      task_entry(task, 'task_completed', task.done_at)
    end
    created + completed
  end

  def task_entry(task, type, occurred_at)
    {
      id: "#{type}-#{task.id}", type: type, occurred_at: occurred_at,
      title: task.title, body: task.message_content.presence,
      scheduled_at: task.scheduled_at, actor_name: nil, attachments: []
    }
  end

  def history_entries
    scoped(deal.events.where(kind: HISTORY_KINDS), 'events.created_at').map do |event|
      {
        id: "event-#{event.id}", type: event.kind, occurred_at: event.created_at,
        title: event.title, body: event.content.presence, actor_name: nil, attachments: []
      }
    end
  end

  # Só a conversa vinculada a este negócio; sem conversa, sem mensagem.
  def message_entries
    return [] if deal.conversation_id.blank?

    messages = deal.conversation.messages
                   .where(message_type: %i[incoming outgoing])
                   .includes(:sender, :attachments)
    scoped(messages, 'messages.created_at').map do |message|
      {
        id: "message-#{message.id}", type: 'message', occurred_at: message.created_at,
        title: nil, body: message.content.presence,
        direction: message.message_type, private: message.private?,
        actor_name: message.sender&.name,
        attachments: message.attachments.filter_map do |attachment|
          data = attachment.push_event_data
          next if data.blank?

          { filename: nil, url: data[:data_url], content_type: data[:file_type] }
        end
      }
    end
  end

  def creation_entry
    return [] if before && deal.created_at >= before

    [{
      id: "deal-created-#{deal.id}", type: 'deal_created', occurred_at: deal.created_at,
      title: deal.name, body: nil, actor_name: deal.creator&.name, attachments: []
    }]
  end

  def attachment_data(file)
    {
      id: file.id, filename: file.filename.to_s, content_type: file.content_type,
      byte_size: file.byte_size,
      url: Rails.application.routes.url_helpers.rails_blob_path(file, only_path: true)
    }
  end
end
