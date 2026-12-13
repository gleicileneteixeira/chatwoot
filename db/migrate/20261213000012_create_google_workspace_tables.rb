class CreateGoogleWorkspaceTables < ActiveRecord::Migration[7.1]
  def change
    create_table :google_connections do |t|
      t.references :account, null: false, foreign_key: true
      t.references :user, null: false, foreign_key: true
      t.string :google_email, null: false
      t.text :access_token
      t.text :refresh_token
      t.datetime :expires_at
      t.string :calendar_id, null: false, default: 'primary'
      t.boolean :sync_calendar, null: false, default: true
      t.boolean :sync_contacts, null: false, default: true
      t.datetime :last_synced_at
      t.text :last_error
      t.timestamps
    end
    add_index :google_connections, %i[account_id user_id], unique: true

    create_table :google_sync_links do |t|
      t.references :google_connection, null: false, foreign_key: true
      t.string :syncable_type, null: false
      t.bigint :syncable_id, null: false
      t.string :google_id, null: false
      t.string :etag
      t.datetime :last_synced_at
      t.timestamps
    end
    add_index :google_sync_links, %i[google_connection_id syncable_type syncable_id],
              unique: true, name: 'index_google_sync_links_on_connection_and_syncable'
    add_index :google_sync_links, %i[google_connection_id google_id]

    # Espelho local dos eventos do Google Calendário (aniversário etc.),
    # para a tela de Agendamentos mostrar o calendário igual ao do Google
    # sem depender de chamada externa a cada abertura.
    create_table :google_calendar_events do |t|
      t.references :google_connection, null: false, foreign_key: true
      t.string :google_id, null: false
      t.string :title, null: false, default: ''
      t.text :description
      t.datetime :starts_at, null: false
      t.datetime :ends_at
      t.boolean :all_day, null: false, default: false
      t.string :html_link
      t.datetime :google_updated_at
      t.timestamps
    end
    add_index :google_calendar_events, %i[google_connection_id google_id], unique: true
    add_index :google_calendar_events, :starts_at
  end
end
