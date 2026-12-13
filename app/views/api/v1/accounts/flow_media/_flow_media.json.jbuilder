json.id media.id
json.name media.name
json.kind media.kind
json.file_name media.file.attached? ? media.file.filename.to_s : nil
json.content_type media.file.attached? ? media.file.content_type : nil
