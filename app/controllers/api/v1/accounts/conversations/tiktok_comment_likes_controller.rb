# frozen_string_literal: true

# Botão "Curtir comentário" do cabeçalho: só conversa TikTok comentário.
# DM não tem botão na tela e aqui também é recusada em português.
class Api::V1::Accounts::Conversations::TiktokCommentLikesController < Api::V1::Accounts::Conversations::BaseController
  def create
    result = ::Conversations::TiktokCommentLikeService.new(
      conversation: @conversation, user: Current.user
    ).perform
    if result.ok
      render json: { state: 'liked', liked: true }
    else
      render json: { state: result.state, liked: false, error: result.error },
             status: :unprocessable_entity
    end
  end
end
