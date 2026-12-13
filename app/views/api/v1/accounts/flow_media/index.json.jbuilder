json.payload do
  json.array! @media do |media|
    json.partial! 'api/v1/accounts/flow_media/flow_media', media: media
  end
end
