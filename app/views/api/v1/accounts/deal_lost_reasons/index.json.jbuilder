json.payload do
  json.array! @reasons do |reason|
    json.partial! 'api/v1/accounts/deal_lost_reasons/deal_lost_reason', reason: reason
  end
end
