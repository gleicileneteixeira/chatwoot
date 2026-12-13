class AutomationRobust < ActiveRecord::Migration[7.1]
  def change
    add_column :conversation_flows, :trigger_config, :jsonb, null: false, default: {}
    add_index :conversation_flows, %i[account_id trigger_type active],
              name: 'index_conversation_flows_on_account_trigger_active'

    add_reference :conversation_flow_runs, :deal, foreign_key: true
    change_column_null :conversation_flow_runs, :conversation_id, true
    add_index :conversation_flow_runs, %i[conversation_flow_id created_at],
              name: 'index_conversation_flow_runs_on_flow_and_created'
  end
end
