module Kanban
  # Push de "tarefa vencendo" para quem tem que fazer a tarefa. O Event não
  # guarda usuário, então o destinatário é o responsável do negócio; sem
  # responsável, o responsável da conversa vinculada; por último, quem criou
  # o negócio. Sem nenhum dos três, ninguém é avisado (o job marca como já
  # avisado para não varrer de novo). Só push nesta versão — não entra no
  # sino. Nunca levanta exceção: falha de envio não quebra o job.
  class TaskReminderPushService
    pattr_initialize [:event!]

    def perform
      recipient = deal&.assignee || deal&.conversation&.assignee || deal&.creator
      return false if recipient.blank?
      return false unless VapidService.public_key

      sent = false
      recipient.notification_subscriptions.browser_push.find_each do |subscription|
        sent = send_browser_push(subscription) || sent
      end
      sent
    end

    private

    def deal
      @deal ||= event.deal
    end

    def push_message
      {
        title: I18n.t('deals.task_reminder.title'),
        body: [event.title, deal&.name, event.contact&.name].compact_blank.join(' · '),
        icon: push_icon,
        badge: '/favicon-96x96.png?v=atto43',
        tag: "task_reminder_#{event.id}",
        url: push_url
      }
    end

    def push_icon
      logo = GlobalConfigService.load('LOGO_THUMBNAIL', nil)
      return logo if logo.present? && logo.match?(/\.(png|jpe?g|webp)(\?.*)?\z/i)

      '/favicon-512x512.png?v=atto43'
    end

    # Conversa do negócio quando existe; senão, o kanban de negócios.
    def push_url
      conversation = deal&.conversation
      return "/app/accounts/#{event.account_id}/conversations/#{conversation.display_id}" if conversation.present?

      "/app/accounts/#{event.account_id}/kanban"
    end

    def send_browser_push(subscription)
      WebPush.payload_send(
        message: JSON.generate(push_message),
        endpoint: subscription.subscription_attributes['endpoint'],
        p256dh: subscription.subscription_attributes['p256dh'],
        auth: subscription.subscription_attributes['auth'],
        vapid: {
          subject: ENV.fetch('FRONTEND_URL', 'https://app.chatwoot.com'),
          public_key: VapidService.public_key,
          private_key: VapidService.private_key
        },
        ssl_timeout: 5,
        open_timeout: 5,
        read_timeout: 5
      )
      true
    rescue WebPush::ExpiredSubscription, WebPush::InvalidSubscription, WebPush::Unauthorized => e
      Rails.logger.info "WebPush subscription expired: #{e.message}"
      subscription.destroy!
      false
    rescue StandardError => e
      Rails.logger.error "Task reminder push failed for event #{event.id}: #{e.class} - #{e.message}"
      false
    end
  end
end
