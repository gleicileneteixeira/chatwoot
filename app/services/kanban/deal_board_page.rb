# Página do quadro de negócios: 15 cards por etapa (igual ao Leads),
# com os totais reais de cada etapa calculados no servidor sobre o
# escopo já filtrado. Rolar a coluna pede a página seguinte só daquela
# etapa (stage_id + offset); sem stage_id, vem a primeira página de
# todas as etapas de uma vez.
class Kanban::DealBoardPage
  PER_STAGE = 15
  MAX_PER_STAGE = 50

  def initialize(scope, params)
    @scope = scope
    @params = params
  end

  def perform
    {
      deals: page_deals,
      stage_totals: stage_totals,
      per_stage: per_stage
    }
  end

  private

  def per_stage
    requested = @params[:per_stage].to_i
    requested = PER_STAGE if requested <= 0
    [requested, MAX_PER_STAGE].min
  end

  def page_deals
    if @params[:stage_id].present?
      offset = [@params[:offset].to_i, 0].max
      return @scope.where(stage_id: @params[:stage_id])
                   .reorder(:position, :id)
                   .offset(offset)
                   .limit(per_stage)
    end

    # Primeira página de cada etapa numa consulta só: numera os cards
    # dentro da etapa e fica com os primeiros de cada uma. Sem a
    # ordenação herdada do escopo (stage_id, position, id): ela não
    # faz parte desta consulta e só atrapalha a subconsulta.
    ranked = @scope.reorder(nil).select(
      'deals.id',
      Arel.sql('ROW_NUMBER() OVER (PARTITION BY deals.stage_id ORDER BY deals.position, deals.id) AS board_rank')
    )
    ids = Deal.from(ranked, :ranked_deals).where('board_rank <= ?', per_stage).pluck(:id)
    @scope.where(id: ids).order(:stage_id, :position, :id)
  end

  # Contador e soma do cabeçalho são do total real da etapa (com os
  # filtros aplicados), nunca só dos cards já carregados na tela.
  # A ordenação herdada do escopo (stage_id, position, id) PRECISA
  # sair daqui: agrupando por etapa, o Postgres recusa ordenar por
  # position/id fora do agrupamento e a consulta inteira falhava —
  # o quadro carregava zerado, como se não houvesse negócio nenhum.
  # A subconsulta distinta também evita contar o mesmo negócio duas
  # vezes quando o escopo junta participantes.
  def stage_totals
    base = Deal.from(
      @scope.reorder(nil)
            .select('deals.id', 'deals.stage_id', 'deals.amount_in_cents')
            .distinct,
      :board_deals
    )
    base.group(:stage_id)
        .pluck(:stage_id, Arel.sql('COUNT(*)'), Arel.sql('COALESCE(SUM(board_deals.amount_in_cents), 0)'))
        .to_h { |stage_id, total, amount| [stage_id, { total: total.to_i, amount_in_cents: amount.to_i }] }
  end
end
