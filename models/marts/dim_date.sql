-- Grain: one row per calendar day covering the MetroEats order window.

with spine as (

    {{ dbt_utils.date_spine(
        datepart="day",
        start_date="cast('2024-01-01' as date)",
        end_date="cast('2025-02-06' as date)"
    ) }}

),

dated as (

    select
        {{ metroeats_date_key('cast(date_day as date)') }} as date_key,
        cast(date_day as date) as date_day,
        extract(year from date_day) as year_number,
        extract(quarter from date_day) as quarter_number,
        extract(month from date_day) as month_number,
        {{ metroeats_calendar_label('cast(date_day as date)', 'month') }} as month_name,
        extract(day from date_day) as day_of_month,
        extract(dow from date_day) as day_of_week_number,
        {{ metroeats_calendar_label('cast(date_day as date)', 'day') }} as day_of_week_name,
        case when extract(dow from date_day) in (0, 6) then true else false end as is_weekend
    from spine

)

select * from dated
