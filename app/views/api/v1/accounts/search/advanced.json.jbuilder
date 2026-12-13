json.payload do
  if @result.key?(:contacts)
    json.contacts do
      json.array! @result[:contacts] do |contact|
        json.partial! 'contact', formats: [:json], contact: contact
      end
    end
  end
  if @result.key?(:deals)
    json.deals do
      json.array! @result[:deals] do |deal|
        json.partial! 'deal_search_result', formats: [:json], deal: deal
      end
    end
  end
  if @result.key?(:tasks)
    json.tasks do
      json.array! @result[:tasks] do |task|
        json.partial! 'task_search_result', formats: [:json], task: task
      end
    end
  end
end
json.meta do
  %i[contacts deals tasks].each do |type|
    next unless @result.key?(type)

    json.set! type do
      json.total_count @result[type].total_count
      json.page @result[type].current_page
      json.per_page @result[type].limit_value
    end
  end
end
