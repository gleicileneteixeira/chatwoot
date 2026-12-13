class CreateFlowMedia < ActiveRecord::Migration[7.1]
  def change
    create_table :flow_media do |t|
      t.references :account, null: false, foreign_key: true
      t.string :name, null: false
      t.string :kind, null: false, default: 'file'

      t.timestamps
    end
  end
end
