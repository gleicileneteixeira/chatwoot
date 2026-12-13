json.payload do
  json.partial! 'api/v1/accounts/flow_media/flow_media', media: @media_item
end
