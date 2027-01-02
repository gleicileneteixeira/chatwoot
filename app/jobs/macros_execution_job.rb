class MacrosExecutionJob < ApplicationJob
  queue_as :medium

  # Macro em várias conversas: cada conversa entra na execução em
  # etapas (Macros::ExecutionService). O espaçamento entre
  # conversas do mesmo número/caixa é do portão de envio de 3s por
  # caixa dentro do serviço — disparo nunca sai em rajada no mesmo
  # WhatsApp/TikTok, e ação interna não espera fila.
  def perform(macro, conversation_ids:, user:)
    account = macro.account
    conversations = account.conversations.where(display_id: conversation_ids.to_a)

    return if conversations.blank?

    conversations.each do |conversation|
      ::Macros::ExecutionService.new(macro, conversation, user).perform
    end
  end
end
