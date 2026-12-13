module AccountBackup
  # Roda de hora em hora (config/schedule.yml) e gera o backup das contas
  # com agendamento ligado quando vence a frequência escolhida.
  class ScheduleJob < ApplicationJob
    queue_as :scheduled_jobs

    INTERVALS = { 'daily' => 1.day, 'weekly' => 7.days }.freeze

    def perform
      Account.where("settings -> 'account_backup' ->> 'enabled' = 'true'").find_each do |account|
        config = account.settings['account_backup'] || {}
        interval = INTERVALS[config['frequency']] || INTERVALS['daily']
        last = config['last_generated_at'].presence && Time.zone.parse(config['last_generated_at'])
        next if last && last > interval.ago

        GenerateJob.perform_later(account.id)
      end
    end
  end
end
