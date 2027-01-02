# Continuação agendada da macro (pacote 45): volta na ação certa
# depois do delay de segurança de 3s ou do "Esperar" manual, sem
# segurar worker dormindo e sem travar a tela da atendente.
# execution_id + index são a chave de idempotência: entrega
# duplicada deste job não reenvia mensagem já disparada.
class MacrosExecutionStepJob < ApplicationJob
  queue_as :medium

  def perform(macro, conversation, user, execution_id:, index:, safety_debt: 0, sent_before: false)
    ::Macros::ExecutionService.new(macro, conversation, user).perform(
      index: index, execution_id: execution_id,
      safety_debt: safety_debt, sent_before: sent_before
    )
  end
end
