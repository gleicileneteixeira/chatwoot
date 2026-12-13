class Api::V1::NotificationSubscriptionsController < Api::BaseController
  before_action :set_user

  def create
    notification_subscription = NotificationSubscriptionBuilder.new(user: @user, params: notification_subscription_params).perform

    render json: notification_subscription
  end

  # Botão "Testar notificação" do perfil: manda um push de verdade para a
  # inscrição deste navegador e devolve o resultado, para a tela provar a
  # entrega ou mostrar o erro em português em vez de falhar em silêncio.
  def test
    subscription = current_user.notification_subscriptions.browser_push.find_by(identifier: params[:endpoint])
    if subscription.blank?
      render json: { status: 'failure', message: 'Inscrição deste navegador não encontrada no servidor. Desative e ative as notificações de novo.' },
             status: :not_found
      return
    end

    result = Notification::PushTestService.new(
      user: current_user,
      subscription_ids: [subscription.id],
      title: params[:title],
      body: params[:body],
      tag: 'chatwoot-test-notification'
    ).perform.first

    render json: { status: result[:status], message: result[:message] }
  end

  def destroy
    notification_subscription = current_user.notification_subscriptions
                                            .where(["subscription_attributes->>'push_token' = ?", params[:push_token]]).first
    notification_subscription.destroy! if notification_subscription.present?
    head :ok
  end

  private

  def set_user
    @user = current_user
  end

  def notification_subscription_params
    params.require(:notification_subscription).permit(:subscription_type, subscription_attributes: {})
  end
end
