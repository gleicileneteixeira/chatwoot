class TriggerScheduledItemsJob < ApplicationJob
  queue_as :scheduled_jobs

  def perform
    # trigger the scheduled campaign jobs
    Campaign.where(campaign_type: :one_off,
                   campaign_status: :active).where(scheduled_at: 3.days.ago..Time.current).all.find_each(batch_size: 100) do |campaign|
      Campaigns::TriggerOneoffCampaignJob.perform_later(campaign)
    end

    # Job to reopen snoozed conversations
    Conversations::ReopenSnoozedConversationsJob.perform_later

    # Job to reopen snoozed notifications
    Notification::ReopenSnoozedNotificationsJob.perform_later

    # Job to send deal task messages whose scheduled time has arrived
    Kanban::DealTaskMessageJob.perform_later

    # Job to push-notify the assignee when a reminder task comes due
    Kanban::TaskReminderJob.perform_later

    # Varredura dos gatilhos de fluxo por tempo (sem resposta, data
    # chegando, agendamento próximo)
    ConversationFlows::TriggerSweepJob.perform_later

    # Job to auto-resolve conversations
    Account::ConversationsResolutionSchedulerJob.perform_later

    # Job to sync whatsapp templates
    Channels::Whatsapp::TemplatesSyncSchedulerJob.perform_later
    # Job to sync templates notifica_me
    Channels::NotificaMe::TemplatesSyncSchedulerJob.perform_later
  end
end

TriggerScheduledItemsJob.prepend_mod_with('TriggerScheduledItemsJob')
