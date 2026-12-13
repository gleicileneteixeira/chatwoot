# frozen_string_literal: true

class AddLeadPositionToConversations < ActiveRecord::Migration[7.1]
  # Posição estável do card no kanban de Leads. Antes a coluna era
  # ordenada por last_activity_at, então responder (ou chegar
  # mensagem) fazia o card subir no próximo recarregamento. Agora a
  # ordem é esta posição: nasce igual à ordem atual de cada coluna
  # (atividade mais recente primeiro) e depois só muda arrastando
  # manualmente ou mudando de coluna (fim da fila).
  def up
    add_column :conversations, :lead_position, :float
    add_index :conversations, %i[account_id lead_column_id status lead_position],
              name: 'index_conversations_on_lead_board_position'

    execute <<~SQL
      UPDATE conversations
      SET lead_position = ranked.position
      FROM (
        SELECT id,
               ROW_NUMBER() OVER (
                 PARTITION BY account_id, lead_column_id,
                              CASE WHEN lead_column_id IS NULL THEN status END
                 ORDER BY last_activity_at DESC, id DESC
               ) * 1024.0 AS position
        FROM conversations
      ) ranked
      WHERE conversations.id = ranked.id
    SQL
  end

  def down
    remove_index :conversations, name: 'index_conversations_on_lead_board_position'
    remove_column :conversations, :lead_position
  end
end
