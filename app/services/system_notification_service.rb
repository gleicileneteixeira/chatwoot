# Avisos do sistema no sino (com favicon/push): caixa que falhou ao enviar
# ou desconectou e agendamento vencendo/vencido. Anti-spam: por usuário,
# tipo e chave de dedupe, não repete enquanto houver um não lido nem dentro
# do cooldown — caixa caindo toda hora gera um aviso, não dezenas.
class SystemNotificationService
  INBOX_COOLDOWN = 6.hours
  SEND_FAILED_COOLDOWN = 1.hour
  # Parado: no máximo 1 aviso por dia de cada lead/negócio (e nunca
  # repete enquanto o anterior estiver não lido).
  STALE_COOLDOWN = 24.hours
  # Padrões razoáveis: lead sem mensagem há 24h esfria; negócio sem
  # movimentação há 3 dias precisa de próximo passo.
  STALE_DEFAULTS = { 'lead_enabled' => true, 'lead_hours' => 24, 'deal_enabled' => true, 'deal_days' => 3 }.freeze

  class << self
    def inbox_send_failed(message)
      inbox = message.inbox
      conversation = message.conversation
      notify(
        account: message.account, type: :inbox_send_failed, actor: inbox,
        recipients: inbox_recipients(inbox),
        dedupe_key: "inbox_send_failed:#{inbox.id}", cooldown: SEND_FAILED_COOLDOWN,
        title: "Caixa #{inbox.name} não conseguiu enviar",
        body: [conversation&.contact&.name, message.external_error.presence].compact_blank.join(' · '),
        icon: 'channel_alert', channel_type: inbox.channel_type, tiktok_lite: inbox.try(:tiktok_lite?) || false,
        url: conversation ? "/app/accounts/#{message.account_id}/conversations/#{conversation.display_id}" : nil
      )
    rescue StandardError => e
      Rails.logger.error "System notification (send failed) error: #{e.class} - #{e.message}"
    end

    def inbox_disconnected(inbox)
      notify(
        account: inbox.account, type: :inbox_disconnected, actor: inbox,
        recipients: inbox_recipients(inbox),
        dedupe_key: "inbox_disconnected:#{inbox.id}", cooldown: INBOX_COOLDOWN,
        title: "Caixa #{inbox.name} desconectou",
        body: 'Reconecte a caixa para voltar a receber e enviar mensagens.',
        icon: 'channel_alert', channel_type: inbox.channel_type, tiktok_lite: inbox.try(:tiktok_lite?) || false,
        url: "/app/accounts/#{inbox.account_id}/settings/inboxes/#{inbox.id}"
      )
    rescue StandardError => e
      Rails.logger.error "System notification (disconnected) error: #{e.class} - #{e.message}"
    end

    def task_due(event, overdue:)
      recipient = event.deal&.assignee || event.deal&.conversation&.assignee || event.deal&.creator
      return if recipient.blank?

      when_label = event.scheduled_at&.strftime('%d/%m às %H:%M')
      notify(
        account: event.account, type: overdue ? :task_overdue : :task_due_soon, actor: event,
        recipients: [recipient],
        dedupe_key: "#{overdue ? 'task_overdue' : 'task_due_soon'}:#{event.id}", cooldown: nil,
        title: overdue ? "Agendamento vencido: #{event.title}" : "Agendamento vencendo: #{event.title}",
        # Nome da pessoa + observação/notas da tarefa, como ela pediu.
        body: [event.contact&.name, when_label, event.content.presence, event.deal&.name].compact_blank.join(' · '),
        icon: 'calendar',
        url: event.deal&.conversation ? "/app/accounts/#{event.account_id}/conversations/#{event.deal.conversation.display_id}" : "/app/accounts/#{event.account_id}/schedules"
      )
    rescue StandardError => e
      Rails.logger.error "System notification (task) error: #{e.class} - #{e.message}"
    end

    def stale_settings(account)
      STALE_DEFAULTS.merge(account.settings&.dig('stale_alerts') || {})
    end

    def lead_stale(conversation, hours)
      recipient = conversation.assignee
      recipients = recipient ? [recipient] : conversation.account.administrators.to_a
      notify(
        account: conversation.account, type: :lead_stale, actor: conversation,
        recipients: recipients,
        dedupe_key: "lead_stale:#{conversation.id}", cooldown: STALE_COOLDOWN,
        title: "Lead parado: #{conversation.contact&.name}",
        body: "Sem nenhuma mensagem há mais de #{hours}h · #{conversation.inbox&.name}",
        icon: 'hourglass',
        url: "/app/accounts/#{conversation.account_id}/conversations/#{conversation.display_id}"
      )
    rescue StandardError => e
      Rails.logger.error "System notification (lead stale) error: #{e.class} - #{e.message}"
    end

    def deal_stale(deal, days)
      recipient = deal.assignee || deal.creator
      recipients = recipient ? [recipient] : deal.account.administrators.to_a
      notify(
        account: deal.account, type: :deal_stale, actor: deal,
        recipients: recipients,
        dedupe_key: "deal_stale:#{deal.id}", cooldown: STALE_COOLDOWN,
        title: "Negócio parado: #{deal.name}",
        body: [deal.contact&.name, deal.stage&.name, "sem movimentação há mais de #{days} dia(s)"].compact_blank.join(' · '),
        icon: 'hourglass',
        url: deal.conversation ? "/app/accounts/#{deal.account_id}/conversations/#{deal.conversation.display_id}" : "/app/accounts/#{deal.account_id}/kanban"
      )
    rescue StandardError => e
      Rails.logger.error "System notification (deal stale) error: #{e.class} - #{e.message}"
    end

    private

    # Quem usa a caixa; sem membros, administradores da conta.
    def inbox_recipients(inbox)
      members = inbox.members.to_a
      return members if members.any?

      inbox.account.administrators.to_a
    end

    def notify(account:, type:, actor:, recipients:, dedupe_key:, cooldown:, title:, body:, icon:, url:, channel_type: nil, tiktok_lite: false)
      recipients.each do |user|
        next if duplicate?(user, type, dedupe_key, cooldown)

        Notification.create!(
          account: account, user: user, notification_type: type, primary_actor: actor,
          meta: { 'system' => true, 'dedupe_key' => dedupe_key, 'title' => title, 'body' => body,
                  'icon' => icon, 'url' => url, 'channel_type' => channel_type, 'tiktok_lite' => tiktok_lite }
        )
      end
    end

    def duplicate?(user, type, dedupe_key, cooldown)
      scope = Notification.where(user: user, notification_type: type)
                          .where("meta->>'dedupe_key' = ?", dedupe_key)
      return true if scope.where(read_at: nil).exists?
      return false if cooldown.blank?

      scope.where(created_at: cooldown.ago..).exists?
    end
  end
end
