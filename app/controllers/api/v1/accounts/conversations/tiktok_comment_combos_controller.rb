# frozen_string_literal: true

# Ação combinada do cabeçalho (só conversa TikTok comentário, clique manual
# com textos editáveis aprovados no modal): curtir → responder o comentário
# → chamar no DM. Falha parcial devolve os passos e o motivo em português;
# tentar de novo retoma só do passo que faltou, sem repetir o concluído.
class Api::V1::Accounts::Conversations::TiktokCommentCombosController < Api::V1::Accounts::Conversations::BaseController
  def create
    result = ::Conversations::TiktokCommentComboService.new(
      conversation: @conversation,
      reply_text: params[:reply_text],
      dm_text: params[:dm_text],
      user: Current.user
    ).perform
    render json: {
      ok: result.ok,
      state: result.state,
      steps: result.steps,
      error: result.error,
      reply_message_id: result.reply_message_id,
      dm_conversation_id: result.dm_conversation_id
    }, status: result.ok ? :ok : :unprocessable_entity
  end
end
