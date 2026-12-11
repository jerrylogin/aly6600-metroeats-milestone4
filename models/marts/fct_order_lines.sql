-- Grain: one row per order line item (star-schema primary fact).
-- Tip is intentionally absent — it lives on fct_orders at order grain.
-- Restaurant FK follows the order restaurant (not the menu catalog restaurant).

with lines as (

    select * from {{ ref('int_order_lines') }}

),

customers as (

    select * from {{ ref('dim_customer') }}

),

joined as (

    select
        line.order_line_key,
        line.order_id,              -- degenerate dimension
        line.line_no,               -- degenerate dimension
        line.payment_method,        -- degenerate dimension
        line.order_status,          -- degenerate dimension

        {{ metroeats_date_key('line.order_date') }} as date_key,
        customer.customer_key,
        restaurant.restaurant_key,
        item.item_key,
        driver.driver_key,

        line.quantity,
        line.unit_price,            -- transaction price charged on the line
        line.discount_amount,
        line.line_total,
        cast(line.line_total * restaurant.commission_rate as decimal(12, 2)) as estimated_commission,
        case
            when item.catalog_restaurant_id is distinct from line.restaurant_id then true
            else false
        end as is_restaurant_item_conflict

    from lines as line
    -- Seed extract is current-state only: first snapshot version starts at run time.
    -- Join the current customer version; point-in-time key lookup applies after real SCD changes.
    left join customers as customer
        on line.customer_id = customer.customer_natural_key
       and customer.is_current = 'Y'
    left join {{ ref('dim_restaurant') }} as restaurant
        on line.restaurant_id = restaurant.restaurant_natural_key
    left join {{ ref('dim_menu_item') }} as item
        on line.item_id = item.item_natural_key
    left join {{ ref('dim_driver') }} as driver
        on line.driver_id = driver.driver_natural_key

)

select * from joined
