# Namespace aninhado (não compacto): carregar este arquivo define Kanban,
# sem depender de outro arquivo ter definido o módulo antes (sidekiq
# constantizava Kanban::TaskReminderJob e caía em uninitialized constant Kanban).
module Kanban
  class PipelineAutomationJob < ApplicationJob
    queue_as :scheduled_jobs

    def perform
      run_overdue_task_rules
      run_stalled_deal_rules
      refresh_open_deal_scores
    end

    private

    # Tarefa vencida e não concluída: dispara as regras de 'task_overdue'
    # do funil do negócio, uma vez por tarefa (dedup "task:<id>").
    def run_overdue_task_rules
      Event.where(kind: 'activity', done_at: nil)
           .where.not(scheduled_at: nil, deal_id: nil)
           .where('scheduled_at < ?', Time.current)
           .includes(deal: { pipeline: :pipeline_automations })
           .find_each do |event|
        deal = event.deal
        next if deal.blank? || deal.pipeline.blank?
        next unless deal.pipeline.pipeline_automations.enabled.any? { |rule| rule.trigger == 'task_overdue' }

        Kanban::PipelineAutomationRunner.new(
          deal: deal, trigger: 'task_overdue', context: { event_id: event.id, dedup_key: "task:#{event.id}" }
        ).perform
      end
    end

    # Negócio parado sem movimentação há N dias: dispara as regras de
    # 'deal_stalled' do funil, uma vez por parada (dedup com a data da
    # última troca de etapa). Só negócios abertos.
    def run_stalled_deal_rules
      PipelineAutomation.enabled.where(trigger: 'deal_stalled').includes(pipeline: :deals).find_each do |rule|
        days = (rule.trigger_config['days'] || rule.trigger_config[:days] || 0).to_i
        next unless days.positive?

        rule.pipeline.deals.open.includes(:events, :pipeline).find_each do |deal|
          last_change = deal.last_stage_change_at || deal.created_at
          next unless last_change <= days.days.ago

          Kanban::PipelineAutomationRunner.new(
            deal: deal, trigger: 'deal_stalled',
            context: { days: days, dedup_key: "stalled:#{last_change.to_i}" }
          ).perform
        end
      end
    end

    # Recalcula a pontuação dos negócios abertos: pega regras que dependem
    # de algo que muda com o tempo (idade do card, resposta do contato) e
    # que nenhum callback do negócio alcança.
    def refresh_open_deal_scores
      Deal.open.includes(:pipeline, :events).find_each do |deal|
        Kanban::LeadScorer.new(deal).recalculate!
      end
    end
  end
end
