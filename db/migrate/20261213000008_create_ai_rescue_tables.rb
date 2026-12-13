class CreateAiRescueTables < ActiveRecord::Migration[7.1]
  def change
    create_table :ai_rescue_configs do |t|
      t.references :account, null: false, foreign_key: true
      t.references :inbox, null: false, foreign_key: true
      t.boolean :enabled, null: false, default: false
      t.integer :wait_minutes, null: false, default: 30
      t.text :prompt
      t.boolean :strict_knowledge, null: false, default: true
      t.text :fallback_message
      t.integer :history_limit, null: false, default: 20
      t.boolean :consult_leads, null: false, default: true
      t.boolean :consult_deals, null: false, default: true
      t.timestamps
    end
    add_index :ai_rescue_configs, [:account_id, :inbox_id], unique: true
    create_table :ai_knowledge_documents do |t|
      t.references :account, null: false, foreign_key: true
      t.references :ai_rescue_config, null: false, foreign_key: true
      t.string :name, null: false
      t.string :source_type, null: false, default: 'upload'
      t.string :source_url
      t.text :content
      t.string :status, null: false, default: 'pending'
      t.text :error
      t.timestamps
    end
    create_table :ai_rescue_logs do |t|
      t.references :account, null: false, foreign_key: true
      t.references :ai_rescue_config, null: false, foreign_key: true
      t.references :conversation, null: false, foreign_key: true
      t.bigint :last_incoming_message_id, null: false
      t.bigint :message_id
      t.string :status, null: false
      t.text :reason
      t.text :response
      t.timestamps
    end
    add_index :ai_rescue_logs, [:ai_rescue_config_id, :last_incoming_message_id], unique: true, name: 'idx_ai_rescue_dedupe'
  end
end
