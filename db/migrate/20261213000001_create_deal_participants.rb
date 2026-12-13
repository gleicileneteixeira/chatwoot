# frozen_string_literal: true

class CreateDealParticipants < ActiveRecord::Migration[7.1]
  # Participantes adicionais do negócio, opcionais: o responsável
  # principal continua em deals.assignee_id (ou o criador, quando não
  # há responsável). Sem participantes, nada muda para quem não usa.
  def change
    create_table :deal_participants do |t|
      t.references :deal, null: false, foreign_key: true
      t.references :user, null: false, foreign_key: true
      t.timestamps
    end
    add_index :deal_participants, %i[deal_id user_id], unique: true
  end
end
