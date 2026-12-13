# frozen_string_literal: true

class AddRemindedAtToEvents < ActiveRecord::Migration[7.1]
  def change
    # Quando o aviso de "tarefa vencendo" foi enviado (ou dispensado pela
    # trava anti-despejo). Nulo = ainda não avisado.
    add_column :events, :reminded_at, :datetime
    add_index :events, %i[schedule_type reminded_at scheduled_at],
              name: 'index_events_on_schedule_type_reminded_at_scheduled_at'
  end
end
