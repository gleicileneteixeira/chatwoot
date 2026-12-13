json.payload do
  json.array! @columns do |column|
    json.partial! 'api/v1/accounts/lead_columns/lead_column', column: column
  end
end
json.board_order @board_order
json.hidden_columns @hidden_columns
json.fixed_column_colors @fixed_column_colors
