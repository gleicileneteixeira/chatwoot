module ConversationFlows
  # Exportar o fluxo como arquivo portátil (ver PortableFlow): sem
  # token de webhook, sem caixa e sem id de atendente/equipe/etapa/
  # funil/coluna/macro/SLA/mídia nos configs. Ligações entre blocos
  # (próximo/sim/não, casos do switch e destino do tempo esgotado)
  # viram ref do bloco de destino.
  class ExporterService
    def initialize(flow)
      @flow = flow
    end

    def perform
      steps = @flow.steps.reorder(:position, :id).to_a
      ref_by_id = steps.each_with_index.to_h { |step, index| [step.id, "step_#{index + 1}"] }
      {
        format: PortableFlow::FORMAT,
        version: PortableFlow::VERSION,
        exported_at: Time.current.iso8601,
        flow: {
          name: @flow.name,
          trigger_type: @flow.trigger_type,
          trigger_config: PortableFlow.sanitize(@flow.trigger_config || {}),
          steps: steps.map { |step| export_step(step, ref_by_id) }
        }
      }
    end

    private

    def export_step(step, ref_by_id)
      {
        ref: ref_by_id[step.id],
        block_type: step.block_type,
        position: step.position,
        config: PortableFlow.sanitize(step.config || {}, ref_by_id: ref_by_id),
        next_ref: ref_by_id[step.next_step_id],
        true_ref: ref_by_id[step.true_step_id],
        false_ref: ref_by_id[step.false_step_id]
      }
    end
  end
end
