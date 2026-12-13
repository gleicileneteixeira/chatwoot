json.id deal_product.id
json.deal_id deal_product.deal_id
json.product_id deal_product.product_id
json.product_name deal_product.product&.name
json.quantity deal_product.quantity
json.unit_amount_cents deal_product.unit_amount_cents
json.line_total_cents deal_product.line_total_cents
json.track_stock deal_product.product&.track_stock || false
json.quantity_available deal_product.product&.quantity_available
json.low_stock deal_product.product&.low_stock? || false
json.out_of_stock deal_product.product&.out_of_stock? || false
