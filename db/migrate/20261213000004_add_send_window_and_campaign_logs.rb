class AddSendWindowAndCampaignLogs < ActiveRecord::Migration[7.1]
  def change
    add_column :campaigns, :send_window, :jsonb, default: {}, null: false

    create_table :campaign_logs do |t|
      t.references :campaign, null: false, foreign_key: true
      t.references :contact, foreign_key: true
      t.string :name
      t.string :phone_number
      t.string :status, null: false, default: 'pending'
      t.text :reason
      t.jsonb :variables, default: {}, null: false
      t.datetime :sent_at

      t.timestamps
    end
    add_index :campaign_logs, %i[campaign_id status]
    add_index :campaign_logs, %i[campaign_id phone_number]
  end
end
