json.id deal.id
json.name deal.name
json.status deal.status
json.priority_level deal.priority_level
json.position deal.position
json.amount_in_cents deal.amount_in_cents
json.score deal.score
json.score_category deal.score_category
json.source deal.source
json.contact_type deal.contact_type
json.company_name deal.company_name
json.value_mode deal.value_mode
json.products_total_cents deal.products_total_cents
json.products deal.deal_products.includes(:product) do |deal_product|
  json.id deal_product.id
  json.product_id deal_product.product_id
  json.product_name deal_product.product&.name
  json.quantity deal_product.quantity
  json.unit_amount_cents deal_product.unit_amount_cents
  json.line_total_cents deal_product.line_total_cents
  json.track_stock deal_product.product&.track_stock || false
  json.quantity_available deal_product.product&.quantity_available
  json.low_stock deal_product.product&.low_stock? || false
  json.out_of_stock deal_product.product&.out_of_stock? || false
end
json.custom_attributes deal.custom_attributes
json.lost_reason deal.lost_reason
json.won_at deal.won_at
json.lost_at deal.lost_at
json.expected_close_at deal.expected_close_at
json.last_stage_change_at deal.last_stage_change_at
json.pipeline_id deal.pipeline_id
json.stage_id deal.stage_id
json.contact_id deal.contact_id
json.conversation_id deal.conversation_id
json.creator_id deal.creator_id
json.assignee_id deal.assignee_id
json.participant_ids deal.participants.map(&:id)
json.participants deal.participants do |participant|
  json.id participant.id
  json.name participant.name
  json.avatar_url participant.avatar_url
end
json.additional_contact_ids deal.additional_contacts.map(&:id)
json.additional_contacts deal.additional_contacts do |additional_contact|
  json.id additional_contact.id
  json.name additional_contact.name
  json.email additional_contact.email
  json.phone_number additional_contact.phone_number
end
json.created_at deal.created_at
json.updated_at deal.updated_at
if deal.contact.present?
  json.contact do
    json.id deal.contact.id
    json.name deal.contact.name
    json.email deal.contact.email
    json.phone_number deal.contact.phone_number
    json.thumbnail deal.contact.avatar_url
    json.custom_attributes deal.contact.custom_attributes
  end
end
if deal.conversation.present?
  json.conversation do
    json.id deal.conversation.id
    json.display_id deal.conversation.display_id
    json.channel_type deal.conversation.inbox&.channel_type
    json.medium deal.conversation.inbox&.channel.try(:medium)
    json.tiktok_lite deal.conversation.inbox&.tiktok_lite? || false
    json.inbox_name deal.conversation.inbox&.name
  end
end
if deal.creator.present?
  json.creator do
    json.id deal.creator.id
    json.name deal.creator.name
    json.avatar_url deal.creator.avatar_url
  end
end
if deal.assignee.present?
  json.assignee do
    json.id deal.assignee.id
    json.name deal.assignee.name
    json.avatar_url deal.assignee.avatar_url
  end
end
next_event = deal.next_event_planned
if next_event.present?
  json.next_event do
    json.id next_event.id
    json.title next_event.title
    json.scheduled_at next_event.scheduled_at
    json.done next_event.done?
    json.overdue next_event.overdue?
    json.due_today next_event.due_today?
  end
end
