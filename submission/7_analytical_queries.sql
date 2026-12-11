-- Jerry Sun · ALY6600 Final Project Milestone 3 · MetroEats
-- Analytical queries against the MetroEats star schema (Milestone 3).
-- Run after: dbt seed && dbt snapshot && dbt run
-- DuckDB path: final_project/milestone3/metroeats/metroeats.duckdb
-- Schema: main (DuckDB), metroeats (PostgreSQL). On PostgreSQL run:
-- SET search_path TO metroeats, public;

-- Q1: Ranking — Which restaurants lead delivered merchandise revenue in the
--     latest 90 dataset days, with dense rank and row number within cuisine?
WITH reporting_period AS (
    SELECT MAX(d.date_day) AS last_day
    FROM fct_order_lines AS f
    JOIN dim_date AS d ON f.date_key = d.date_key
),
restaurant_revenue AS (
    SELECT
        r.cuisine,
        r.restaurant_name,
        r.city,
        SUM(f.line_total) AS merchandise_revenue,
        COUNT(DISTINCT f.order_id) AS delivered_orders
    FROM fct_order_lines AS f
    JOIN dim_restaurant AS r ON f.restaurant_key = r.restaurant_key
    JOIN dim_date AS d ON f.date_key = d.date_key
    CROSS JOIN reporting_period AS p
    WHERE f.order_status = 'Delivered'
      AND d.date_day >= p.last_day - INTERVAL '89 day'
      AND d.date_day <= p.last_day
    GROUP BY r.cuisine, r.restaurant_name, r.city
)
SELECT
    cuisine,
    restaurant_name,
    city,
    merchandise_revenue,
    delivered_orders,
    DENSE_RANK() OVER (
        ORDER BY merchandise_revenue DESC
    ) AS revenue_rank_overall,
    ROW_NUMBER() OVER (
        PARTITION BY cuisine
        ORDER BY merchandise_revenue DESC, restaurant_name
    ) AS revenue_rank_within_cuisine
FROM restaurant_revenue
ORDER BY merchandise_revenue DESC, restaurant_name
LIMIT 20;


-- Q2: Running total + LAG — For each restaurant city, show monthly delivered
--     merchandise with a running YTD total and month-over-month change.
WITH monthly AS (
    SELECT
        r.city,
        d.year_number,
        d.month_number,
        d.month_name,
        SUM(f.line_total) AS monthly_revenue,
        COUNT(DISTINCT f.order_id) AS monthly_orders
    FROM fct_order_lines AS f
    JOIN dim_restaurant AS r ON f.restaurant_key = r.restaurant_key
    JOIN dim_date AS d ON f.date_key = d.date_key
    WHERE f.order_status = 'Delivered'
    GROUP BY r.city, d.year_number, d.month_number, d.month_name
)
SELECT
    city,
    year_number,
    month_name,
    monthly_revenue,
    monthly_orders,
    SUM(monthly_revenue) OVER (
        PARTITION BY city, year_number
        ORDER BY month_number
    ) AS ytd_revenue,
    monthly_revenue - LAG(monthly_revenue) OVER (
        PARTITION BY city
        ORDER BY year_number, month_number
    ) AS mom_revenue_change
FROM monthly
ORDER BY city, year_number, month_number;


-- Q3: CTE + LEAD — Among Gold loyalty customers, compare each delivered order's
--     merchandise to the customer's next delivered order (lead) to spot spend drops.
WITH gold_orders AS (
    SELECT
        c.customer_natural_key,
        c.first_name,
        c.last_name,
        c.loyalty_tier,
        c.city,
        o.order_id,
        d.date_day,
        o.merchandise_total,
        o.tip_amount
    FROM fct_orders AS o
    JOIN dim_customer AS c ON o.customer_key = c.customer_key
    JOIN dim_date AS d ON o.date_key = d.date_key
    WHERE c.loyalty_tier = 'Gold'
      AND o.order_status = 'Delivered'
),
sequenced AS (
    SELECT
        customer_natural_key,
        first_name,
        last_name,
        city,
        order_id,
        date_day,
        merchandise_total,
        tip_amount,
        LEAD(merchandise_total) OVER (
            PARTITION BY customer_natural_key
            ORDER BY date_day, order_id
        ) AS next_order_merchandise,
        LEAD(date_day) OVER (
            PARTITION BY customer_natural_key
            ORDER BY date_day, order_id
        ) AS next_order_date
    FROM gold_orders
)
SELECT
    customer_natural_key,
    first_name,
    last_name,
    city,
    order_id,
    date_day,
    merchandise_total,
    next_order_date,
    next_order_merchandise,
    next_order_merchandise - merchandise_total AS spend_change_to_next_order
FROM sequenced
WHERE next_order_merchandise IS NOT NULL
ORDER BY spend_change_to_next_order ASC, customer_natural_key
LIMIT 25;
