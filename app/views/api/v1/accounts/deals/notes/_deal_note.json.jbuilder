json.id note.id
json.body note.body
json.deal_id note.deal_id
json.created_at note.created_at
json.updated_at note.updated_at
json.user do
  json.id note.user.id
  json.name note.user.name
end
json.attachments note.attachments.map { |file|
  {
    id: file.id, filename: file.filename.to_s, content_type: file.content_type,
    byte_size: file.byte_size,
    url: Rails.application.routes.url_helpers.rails_blob_path(file, only_path: true)
  }
}
