class AddTriggerEventKeyIndexToConversationFlowRuns < ActiveRecord::Migration[7.1]
  # Dedupe dos gatilhos por evento: o mesmo evento (mensagem sem
  # resposta, data do contato, agendamento, contato novo, primeira
  # mensagem, tarefa concluída) nunca gera dois runs de verdade no
  # mesmo fluxo, mesmo com varreduras/listener concorrentes. Runs
  # bloqueados por público/horário não carregam a chave, então não
  # consomem o evento.
  def change
    add_index :conversation_flow_runs, [:conversation_flow_id, "(data->>'trigger_event_key')"],
              unique: true, where: "(data->>'trigger_event_key') IS NOT NULL",
              name: 'index_flow_runs_on_flow_and_trigger_event_key'
  end
end
