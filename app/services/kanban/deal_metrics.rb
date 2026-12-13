# Métricas de conversão do funil para a tela de Relatórios do Kanban.
# Tudo agregado no servidor em poucas consultas (sem baixar negócio por
# negócio para o navegador, sem polling): a tela pede uma vez ao abrir e
# de novo só quando a usuária troca o período ou o funil.
#
# De onde vem cada número:
# - Funil por etapa: negócios CRIADOS no período (deals.created_at),
#   agrupados pela etapa ATUAL (deals.stage_id). "Chegaram até a etapa"
#   é quem está nela ou numa etapa depois dela. É uma aproximação
#   honesta: o histórico de movimentação (events kind
#   deal_stage_change) só guardava o título em texto, sem os ids das
#   etapas, então não dá para contar entradas reais por etapa no
#   passado. Quem voltou uma etapa conta na etapa atual; quem nasceu
#   direto numa etapa avançada conta como se tivesse passado pelas
#   anteriores. A partir desta versão o histórico passa a guardar os
#   ids (events.content), o que permite a conta exata no futuro.
# - Ganhos/perdidos/valor: deals.won_at / deals.lost_at dentro do
#   período, valor em deals.amount_in_cents.
# - Motivos de perda: deals.lost_reason dos perdidos no período.
# - Tempo de primeira resposta: conversations.first_reply_created_at
#   menos conversations.created_at, das conversas criadas no período
#   que já tiveram resposta (média e mediana no banco).
# - Ranking: conversas com primeira resposta no período por
#   conversations.assignee_id (responsável ATUAL da conversa) e
#   negócios ganhos no período por deals.assignee_id.
class Kanban::DealMetrics
  PERIOD_DAYS = [7, 30, 90].freeze
  DEFAULT_DAYS = 30

  def initialize(account:, pipeline_id: nil, days: nil)
    @account = account
    @pipeline = pipeline_id.present? ? account.pipelines.find_by(id: pipeline_id) : nil
    @days = PERIOD_DAYS.include?(days.to_i) ? days.to_i : DEFAULT_DAYS
    @now = Time.current
    @range = (@now - @days.days)...@now
    @previous_range = (@now - (2 * @days).days)...(@now - @days.days)
  end

  def perform
    {
      period_days: @days,
      funnel: funnel,
      cohort: cohort,
      current: decided_stats(@range).merge(open_snapshot),
      previous: decided_stats(@previous_range),
      loss_reasons: loss_reasons,
      first_response: first_response,
      ranking: ranking,
      value_by_stage: value_by_stage,
      monthly_decided: monthly_decided
    }
  end

  private

  def deals
    scope = @account.deals
    @pipeline ? scope.where(pipeline_id: @pipeline.id) : scope
  end

  # Negócios criados no período, pela etapa atual: quem está na etapa
  # ou depois dela "chegou até" ela. Conversão = chegaram na próxima /
  # chegaram nesta.
  def funnel
    return [] unless @pipeline

    stages = @pipeline.stages.ordered.to_a
    by_stage = deals.where(created_at: @range).group(:stage_id).count
    reached = stages.map.with_index do |stage, index|
      stages[index..].sum { |later| by_stage[later.id].to_i }
    end
    first = reached.first.to_i

    stages.map.with_index do |stage, index|
      next_reached = reached[index + 1]
      {
        stage_id: stage.id,
        name: stage.name,
        reached: reached[index],
        share_of_first: first.positive? ? (reached[index] * 100.0 / first).round(1) : 0,
        conversion_to_next: if next_reached && reached[index].positive?
                              (next_reached * 100.0 / reached[index]).round(1)
                            end
      }
    end
  end

  def cohort
    scope = deals.where(created_at: @range)
    {
      total: scope.count,
      won: scope.where(status: :won).count,
      lost: scope.where(status: :lost).count
    }
  end

  def decided_stats(range)
    won_count, won_value = count_and_value(deals.where(won_at: range))
    lost_count, lost_value = count_and_value(deals.where(lost_at: range))
    decided = won_count + lost_count
    {
      won_count: won_count,
      won_value_cents: won_value,
      lost_count: lost_count,
      lost_value_cents: lost_value,
      conversion_rate: decided.positive? ? (won_count * 100.0 / decided).round(1) : nil
    }
  end

  def open_snapshot
    count, value = count_and_value(deals.where(status: :open))
    { open_count: count, open_value_cents: value }
  end

  def count_and_value(scope)
    count, value = scope.pick(
      Arel.sql('COUNT(*)'),
      Arel.sql('COALESCE(SUM(deals.amount_in_cents), 0)')
    )
    [count.to_i, value.to_i]
  end

  def loss_reasons
    deals.where(lost_at: @range)
         .group(:lost_reason)
         .order(Arel.sql('COUNT(*) DESC'))
         .limit(10)
         .pluck(:lost_reason, Arel.sql('COUNT(*)'))
         .map { |reason, count| { reason: reason.to_s.strip, count: count.to_i } }
  end

  def first_response
    current = first_response_stats(@range)
    previous = first_response_stats(@previous_range)
    current.merge(
      previous_count: previous[:count],
      previous_avg_seconds: previous[:avg_seconds]
    )
  end

  def first_response_stats(range)
    seconds = 'EXTRACT(EPOCH FROM (conversations.first_reply_created_at - conversations.created_at))'
    count, avg, median = @account.conversations
                                 .where(created_at: range)
                                 .where.not(first_reply_created_at: nil)
                                 .where('conversations.first_reply_created_at >= conversations.created_at')
                                 .pick(
                                   Arel.sql('COUNT(*)'),
                                   Arel.sql("AVG(#{seconds})"),
                                   Arel.sql("PERCENTILE_CONT(0.5) WITHIN GROUP (ORDER BY #{seconds})")
                                 )
    {
      count: count.to_i,
      avg_seconds: avg&.to_f&.round,
      median_seconds: median&.to_f&.round
    }
  end

  # Valor aberto por etapa (gráfico dos Relatórios). Veio para o
  # servidor porque o quadro agora carrega 15 por etapa: contar dos
  # cards carregados subcontaria.
  def value_by_stage
    return [] unless @pipeline

    rows = deals.where(status: :open)
                .group(:stage_id)
                .pluck(:stage_id, Arel.sql('COUNT(*)'), Arel.sql('COALESCE(SUM(deals.amount_in_cents), 0)'))
                .to_h { |stage_id, count, value| [stage_id, { count: count.to_i, value_cents: value.to_i }] }
    @pipeline.stages.ordered.map do |stage|
      row = rows[stage.id] || { count: 0, value_cents: 0 }
      { stage_id: stage.id, name: stage.name, count: row[:count], value_cents: row[:value_cents] }
    end
  end

  # Ganhos x perdidos dos últimos 6 meses (gráfico dos Relatórios),
  # pelo mês do ganho/perda no fuso da aplicação.
  def monthly_decided
    start = @now.beginning_of_month - 5.months
    won = monthly_rows(deals.where(won_at: start..), :won_at)
    lost = monthly_rows(deals.where(lost_at: start..), :lost_at)
    (0..5).map do |index|
      month = start + index.months
      key = month.strftime('%Y-%m')
      {
        key: key,
        won_count: won.dig(key, :count).to_i,
        won_value_cents: won.dig(key, :value_cents).to_i,
        lost_count: lost.dig(key, :count).to_i,
        lost_value_cents: lost.dig(key, :value_cents).to_i
      }
    end
  end

  def monthly_rows(scope, column)
    month_sql = "TO_CHAR(DATE_TRUNC('month', deals.#{column} AT TIME ZONE 'UTC' AT TIME ZONE '#{Time.zone.tzinfo.name}'), 'YYYY-MM')"
    scope.group(Arel.sql(month_sql))
         .pluck(Arel.sql(month_sql), Arel.sql('COUNT(*)'), Arel.sql('COALESCE(SUM(deals.amount_in_cents), 0)'))
         .to_h { |key, count, value| [key, { count: count.to_i, value_cents: value.to_i }] }
  end

  def ranking
    conversations = @account.conversations
                            .where(first_reply_created_at: @range)
                            .group(:assignee_id)
                            .count
    won = deals.where(won_at: @range)
               .group(:assignee_id)
               .pluck(:assignee_id, Arel.sql('COUNT(*)'), Arel.sql('COALESCE(SUM(deals.amount_in_cents), 0)'))
               .to_h { |user_id, count, value| [user_id, { won_count: count.to_i, won_value_cents: value.to_i }] }

    user_ids = (conversations.keys | won.keys).compact
    names = User.where(id: user_ids).pluck(:id, :name).to_h

    (conversations.keys | won.keys)
      .map do |user_id|
        {
          user_id: user_id,
          name: user_id ? names[user_id] : nil,
          conversations: conversations[user_id].to_i,
          won_count: won.dig(user_id, :won_count).to_i,
          won_value_cents: won.dig(user_id, :won_value_cents).to_i
        }
      end
      .sort_by { |row| [-row[:won_value_cents], -row[:conversations], -row[:won_count]] }
      .first(10)
  end
end
