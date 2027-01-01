class Notification::PushNotificationService
  include Rails.application.routes.url_helpers

  pattr_initialize [:notification!]

  def perform
    # Notificação só de mensagem de recebimento: saída da atendente
    # (chat, celular ou automação) nunca gera push/pop-up para ela.
    return if notification.secondary_actor.is_a?(Message) && !notification.secondary_actor.incoming?
    return unless user_subscribed_to_notification?

    notification_subscriptions.each do |subscription|
      send_browser_push(subscription)
      send_fcm_push(subscription)
      send_push_via_chatwoot_hub(subscription)
      send_viper_native_push(subscription)
    end
  end

  private

  delegate :user, to: :notification
  delegate :notification_subscriptions, to: :user
  delegate :notification_settings, to: :user

  def user_subscribed_to_notification?
    notification_setting = notification_settings.find_by(account_id: notification.account.id)
    if notification_setting.blank?
      return true if notification.system?

      Rails.logger.warn("Browser push skipped for #{user.email}: no notification setting for account #{notification.account.id}")
      return false
    end
    return true if notification_setting.public_send("push_#{notification.notification_type}?")

    Rails.logger.info("Browser push skipped for #{user.email}: push_#{notification.notification_type} is off")
    false
  end

  def conversation
    @conversation ||= notification.conversation
  end

  # Estilo WhatsApp: título = contato, corpo = prévia, ícone da instalação e
  # tag por conversa — mensagens novas da mesma conversa substituem/agrupam
  # na mesma notificação em vez de empilhar uma por mensagem. O unread_count
  # alimenta a bolinha no ícone do app (navigator.setAppBadge no sw.js).
  def push_message
    return system_push_message if notification.system?

    {
      title: notification.browser_push_title,
      body: notification.browser_push_body,
      icon: push_icon,
      badge: '/favicon-96x96.png?v=atto43',
      tag: "conversation_#{conversation.account_id}_#{conversation.display_id}",
      renotify: true,
      unread_count: unread_count,
      account_id: conversation.account_id,
      conversation_id: conversation.display_id,
      url: push_url
    }
  end

  # Logo da instalação quando é imagem raster (PNG/JPG); SVG não renderiza
  # como ícone de notificação em vários navegadores, então cai no ícone
  # padrão da instalação.
  def push_icon
    logo = GlobalConfigService.load('LOGO_THUMBNAIL', nil)
    return logo if logo.present? && logo.match?(/\.(png|jpe?g|webp)(\?.*)?\z/i)

    '/favicon-512x512.png?v=atto43'
  end

  # Bolinha do ícone/favicon/título: SÓ conversas pendentes de atendimento
  # (abertas não lidas, mesma contagem da barra lateral). Aviso do sistema
  # nunca entra aqui — misturar faz perder o controle de quem espera
  # atendimento, que é a prioridade. Abrir a conversa baixa; só abrir o
  # atalho não zera.
  def unread_count
    @unread_count ||= ::Conversations::UnreadCounts::Counter.new(account: notification.account, user: user).perform[:all_count]
  rescue StandardError => e
    Rails.logger.warn("Push badge count failed: #{e.message}")
    @unread_count = 0
  end

  def push_url
    return notification.meta&.dig('url').presence || '/' if notification.system?

    app_account_conversation_url(account_id: conversation.account_id, id: conversation.display_id)
  end

  # Aviso do sistema: título/corpo/link do meta, ícone da instalação
  # (favicon) e tag própria para agrupar sem empilhar.
  def system_push_message
    {
      title: notification.push_message_title,
      body: notification.push_message_body,
      icon: push_icon,
      badge: '/favicon-96x96.png?v=atto43',
      tag: "system_#{notification.meta&.dig('dedupe_key')}",
      renotify: true,
      unread_count: unread_count,
      account_id: notification.account_id,
      url: push_url
    }
  end

  def can_send_browser_push?(subscription)
    VapidService.public_key && subscription.browser_push?
  end

  def browser_push_payload(subscription)
    {
      message: JSON.generate(push_message),
      endpoint: subscription.subscription_attributes['endpoint'],
      p256dh: subscription.subscription_attributes['p256dh'],
      auth: subscription.subscription_attributes['auth'],
      vapid: {
        subject: push_url,
        public_key: VapidService.public_key,
        private_key: VapidService.private_key
      },
      ssl_timeout: 5,
      open_timeout: 5,
      read_timeout: 5
    }
  end

  def send_browser_push(subscription)
    return unless can_send_browser_push?(subscription)

    WebPush.payload_send(**browser_push_payload(subscription))
    Rails.logger.info("Browser push sent to #{user.email} with title #{push_message[:title]}")
  rescue StandardError => e
    handle_browser_push_error(e, subscription)
  end

  def handle_browser_push_error(error, subscription)
    case error
    when WebPush::ExpiredSubscription, WebPush::InvalidSubscription, WebPush::Unauthorized
      Rails.logger.info "WebPush subscription expired: #{error.message}"
      subscription.destroy!
    when WebPush::TooManyRequests
      Rails.logger.warn "WebPush rate limited for #{user.email} on account #{notification.account.id}: #{error.message}"
    when Errno::ECONNRESET, Net::OpenTimeout, Net::ReadTimeout, Socket::ResolutionError
      Rails.logger.error "WebPush operation error: #{error.message}"
    else
      ChatwootExceptionTracker.new(error, account: notification.account).capture_exception
      true
    end
  end

  def send_fcm_push(subscription)
    return if notification.system?
    return unless firebase_credentials_present?
    return unless subscription.fcm?

    fcm_service = Notification::FcmService.new(
      GlobalConfigService.load('FIREBASE_PROJECT_ID', nil), GlobalConfigService.load('FIREBASE_CREDENTIALS', nil)
    )
    fcm = fcm_service.fcm_client
    response = fcm.send_v1(fcm_options(subscription))
    remove_subscription_if_error(subscription, response)
  end

  def send_push_via_chatwoot_hub(subscription)
    return if notification.system?
    return if firebase_credentials_present?
    return unless chatwoot_hub_enabled?
    return unless subscription.fcm?

    ChatwootHub.send_push(fcm_options(subscription))
  end

  def send_viper_native_push(subscription)
    return if notification.system?
    return unless native_push_enabled?
    return unless subscription.viper_native?

    sent = Notification::ViperPushRelayService.new(notification: notification, subscription: subscription).perform
    Rails.logger.info("Viper native push sent to #{user.email} with title #{notification.push_message_title}") if sent
  rescue StandardError => e
    Rails.logger.error("Viper native push failed for subscription #{subscription.id}: #{e.class} - #{e.message}")
  end

  def native_push_enabled?
    ActiveModel::Type::Boolean.new.cast(ENV.fetch('VIPER_NATIVE_PUSH_ENABLED', false)) &&
      ENV['VIPER_PUSH_RELAY_URL'].present? &&
      ENV['VIPER_PUSH_RELAY_TOKEN'].present?
  end

  def firebase_credentials_present?
    GlobalConfigService.load('FIREBASE_PROJECT_ID', nil) && GlobalConfigService.load('FIREBASE_CREDENTIALS', nil)
  end

  def chatwoot_hub_enabled?
    ActiveModel::Type::Boolean.new.cast(ENV.fetch('ENABLE_PUSH_RELAY_SERVER', true))
  end

  def remove_subscription_if_error(subscription, response)
    if JSON.parse(response[:body])['results']&.first&.keys&.include?('error')
      subscription.destroy!
    else
      Rails.logger.info("FCM push sent to #{user.email} with title #{notification.push_message_title}")
    end
  end

  def fcm_options(subscription)
    {
      'token': subscription.subscription_attributes['push_token'],
      'data': fcm_data,
      'notification': fcm_notification,
      'android': fcm_android_options,
      'apns': fcm_apns_options,
      'fcm_options': {
        analytics_label: 'Label'
      }
    }
  end

  def fcm_data
    {
      payload: {
        data: {
          notification: notification.fcm_push_data
        }
      }.to_json
    }
  end

  def fcm_notification
    {
      title: notification.push_message_title,
      body: notification.push_message_body
    }
  end

  def fcm_android_options
    {
      priority: 'high',
      notification: {
        notification_count: unread_count
      }
    }
  end

  def fcm_apns_options
    {
      payload: {
        aps: {
          sound: 'default',
          badge: unread_count,
          category: Time.zone.now.to_i.to_s
        }
      }
    }
  end
end
