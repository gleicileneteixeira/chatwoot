# frozen_string_literal: true

# Botão "Chamar no DM" do cabeçalho: só conversa TikTok comentário, envio
# manual com texto editável aprovado no modal. Nunca automático.
class Api::V1::Accounts::Conversations::TiktokDmInvitesController < Api::V1::Accounts::Conversations::BaseController
  def create
    result = ::Conversations::TiktokDmInviteService.new(
      conversation: @conversation, text: params[:text], user: Current.user
    ).perform
    if result.ok
      render json: { state: 'sent', sent: true, dm_conversation_id: result.dm_conversation_id }
    else
      render json: { state: result.state, sent: false, error: result.error },
             status: :unprocessable_entity
    end
  end
end
