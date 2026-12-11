{% macro metroeats_date_key(expr) -%}
    {%- if target.type == 'postgres' -%}
        cast(to_char(cast({{ expr }} as date), 'YYYYMMDD') as integer)
    {%- else -%}
        cast(strftime({{ expr }}, '%Y%m%d') as integer)
    {%- endif -%}
{%- endmacro %}

{% macro metroeats_calendar_label(expr, part) -%}
    {%- if target.type == 'postgres' -%}
        to_char(cast({{ expr }} as date), '{{ "FMMonth" if part == "month" else "FMDay" }}')
    {%- else -%}
        strftime({{ expr }}, '{{ "%B" if part == "month" else "%A" }}')
    {%- endif -%}
{%- endmacro %}
