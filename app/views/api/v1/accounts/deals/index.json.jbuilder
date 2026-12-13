json.payload do
  json.array! @deals do |deal|
    json.partial! 'api/v1/accounts/deals/deal', deal: deal
  end
end
if @stage_totals
  json.meta do
    json.per_stage @per_stage
    json.stage_totals do
      @stage_totals.each do |stage_id, totals|
        json.set! stage_id do
          json.total totals[:total]
          json.amount_in_cents totals[:amount_in_cents]
        end
      end
    end
  end
end
