class AddTriggerEventKeyIndexToConversationFlowRuns < ActiveRecord::Migration[7.1]
  # Dedupe dos gatilhos por evento: o mesmo evento (mensagem sem
  # resposta, data do contato, agendamento, contato novo, primeira
  # mensagem, tarefa concluída) nunca gera dois runs de verdade no
  # mesmo fluxo, mesmo com varreduras/listener concorrentes. Runs
  # bloqueados por público/horário não carregam a chave, então não
  # consomem o evento.
  #
  # Índice de expressão: add_index com string trata a expressão como
  # nome de coluna (foi o que quebrou na subida da 4.18.0-15 com
  # PG::UndefinedColumn), então vai SQL direto, idempotente.
  def up
    execute <<~SQL
      CREATE UNIQUE INDEX IF NOT EXISTS index_flow_runs_on_flow_and_trigger_event_key
        ON conversation_flow_runs (conversation_flow_id, (data->>'trigger_event_key'))
        WHERE (data->>'trigger_event_key') IS NOT NULL
    SQL
  end

  def down
    execute 'DROP INDEX IF EXISTS index_flow_runs_on_flow_and_trigger_event_key'
  end
end
