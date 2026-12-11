{% macro titlecase(expr) -%}
{%- if target.type == 'postgres' -%}
(
    select string_agg(upper(left(word, 1)) || lower(substr(word, 2)), ' ' order by ord)
    from unnest(string_to_array(trim(cast({{ expr }} as varchar)), ' '))
         with ordinality as parts(word, ord)
)
{%- else -%}
trim(
    list_aggregate(
        list_transform(
            string_split(trim(cast({{ expr }} as varchar)), ' '),
            lambda x: upper(x[1]) || lower(substr(x, 2))
        ),
        'string_agg',
        ' '
    )
)
{%- endif -%}
{%- endmacro %}
