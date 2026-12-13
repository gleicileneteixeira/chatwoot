# frozen_string_literal: true

class CreateDealContacts < ActiveRecord::Migration[7.1]
  # Contatos adicionais do negócio, opcionais: o contato principal
  # continua em deals.contact_id (e a conversa vinculada é a dele).
  # Sem adicionais, nada muda para quem não usa.
  def change
    create_table :deal_contacts do |t|
      t.references :deal, null: false, foreign_key: true
      t.references :contact, null: false, foreign_key: true
      t.timestamps
    end
    add_index :deal_contacts, %i[deal_id contact_id], unique: true
  end
end
