json.id flow.id
json.name flow.name
json.trigger_type flow.trigger_type
json.trigger_config flow.trigger_config || {}
json.inbox_id flow.inbox_id
json.webhook_token flow.webhook_token
json.active flow.active
json.created_at flow.created_at
json.updated_at flow.updated_at
json.steps do
  json.array! flow.steps do |step|
    json.id step.id
    json.block_type step.block_type
    json.position step.position
    json.config step.config
    json.next_step_id step.next_step_id
    json.true_step_id step.true_step_id
    json.false_step_id step.false_step_id
  end
end
