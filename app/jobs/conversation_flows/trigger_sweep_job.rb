module ConversationFlows
  # Varredura dos gatilhos por tempo (cliente sem resposta, data
  # chegando, agendamento próximo) a cada 5 minutos, pendurada no
  # TriggerScheduledItemsJob — mesmo padrão dos jobs de tarefa do
  # kanban, em vez de uma entrada própria no config/schedule.yml.
  class TriggerSweepJob < ApplicationJob
    queue_as :scheduled_jobs

    def perform
      TriggerSweepService.perform
    end
  end
end
