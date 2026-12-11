-- Grain: one row per order. Holds tip and order-level rollups.
-- Join tip analyses to line facts via order_id after aggregating lines.

with headers as (

    select * from {{ ref('int_order_headers') }}

),

customers as (

    select * from {{ ref('dim_customer') }}

)

select
    header.order_key,
    header.order_id,                 -- degenerate dimension
    header.payment_method,           -- degenerate dimension
    header.order_status,             -- degenerate dimension

    {{ metroeats_date_key('header.order_date') }} as date_key,
    customer.customer_key,
    restaurant.restaurant_key,
    driver.driver_key,

    header.tip_amount,
    header.line_count,
    header.merchandise_total,
    header.discount_total_known,
    header.lines_missing_discount

from headers as header
left join customers as customer
    on header.customer_id = customer.customer_natural_key
   and customer.is_current = 'Y'
left join {{ ref('dim_restaurant') }} as restaurant
    on header.restaurant_id = restaurant.restaurant_natural_key
left join {{ ref('dim_driver') }} as driver
    on header.driver_id = driver.driver_natural_key
