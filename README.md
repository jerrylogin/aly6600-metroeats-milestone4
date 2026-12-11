# MetroEats (ALY6600 Milestone 4)

This standalone repository builds on the Milestone 3 star schema and adds a Neon PostgreSQL target for Power BI Service. The Milestone 3 evidence is retained below.

Jerry Sun · DuckDB + dbt. One row per order line in `fct_order_lines`. Tip stays on `fct_orders`. Customer city, state, ZIP, and loyalty tier are SCD Type 2.

## Lineage, tests, and query results

dbt Docs lineage. Seeds and sources feed staging, then the star schema, then the two business-rule tests.

![dbt lineage graph](submission/8_dbt_dag.png)

`dbt test` on 2026-12-05: 51 passed, 0 warnings, 0 errors.

![dbt test results](submission/9_dbt_tests_pass.png)

Q1 ranks delivered restaurant merchandise for the latest 90 dataset days.

![Q1 ranking](submission/10_query_q1_ranking.png)

Q2 is monthly merchandise by restaurant city, with a year-to-date total and month-over-month change. Austin 2024 is shown in full.

![Q2 running total](submission/10_query_q2_running_total.png)

Q3 compares each Gold customer's delivered order with their next delivered order.

![Q3 lead](submission/10_query_q3_lead.png)

## Written design and SQL

| File | What it is |
| --- | --- |
| [1_Kimball_Four_Step.docx](submission/1_Kimball_Four_Step.docx) | Business process, grain, dimensions, facts |
| [2_Star_Schema_ERD.png](submission/2_Star_Schema_ERD.png) | Star schema diagram |
| [3_SCD_Decisions.docx](submission/3_SCD_Decisions.docx) | SCD type for each attribute, with the Jack Ito move |
| [4_Dimensional_Modeling_QA.docx](submission/4_Dimensional_Modeling_QA.docx) | Grain, Type 2, star versus 3NF, lifetime value |
| [5_Evolution_Note.docx](submission/5_Evolution_Note.docx) | What changed across the three milestones |
| [6_create_star_schema.sql](submission/6_create_star_schema.sql) | DDL for the star schema |
| [7_analytical_queries.sql](submission/7_analytical_queries.sql) | The three window-function queries |

![Star schema ERD](submission/2_Star_Schema_ERD.png)

## Run the project

From this directory:

```bash
python3 -m venv .venv
source .venv/bin/activate
pip install -r requirements.txt
export DBT_PROFILES_DIR=$PWD
dbt deps
dbt seed
dbt snapshot
dbt run
dbt test
```

`profiles.yml` points DuckDB at `metroeats.duckdb` in this directory. Staging and intermediate models are views. Marts are tables. `customers_snapshot` uses the check strategy on city, state, ZIP, loyalty tier, email, and phone.

After `dbt run`, the queries in `submission/7_analytical_queries.sql` read `fct_order_lines`, `fct_orders`, and the `dim_*` tables.

## Milestone 4: Neon PostgreSQL and Power BI Service

DuckDB (`dev`) remains the default local target. The optional `neon` target
rebuilds the same coursework schema from the seeds using `dbt-postgres`.
It does not copy state or history from the local DuckDB snapshot. Use a
dedicated project database or Neon branch, and only upload coursework data
that is permitted to leave your local machine.

### Build the star schema in Neon

1. In **Neon → Connect**, select the intended branch, database, and transform
   role. Turn off **Connection pooling** to get the direct hostname. The
   transform role must be able to create schemas in that database and own
   its dbt objects. It should not be the account used by Power BI.
2. Install the pinned dependencies in a virtual environment. Copy
   `.env.example` to `.env`, fill in the local values, and keep it out of Git.
   Use a hostname, not the full connection URL, in `DBT_NEON_HOST`.
   The profile uses TLS with hostname and certificate verification. If the
   system trust store is unavailable, set `DBT_NEON_SSL_ROOT_CERT` to a
   trusted local CA bundle instead of weakening TLS.
3. From the project root, run these commands in Bash or zsh:

   ```bash
   python3 -m venv .venv
   source .venv/bin/activate
   python -m pip install -r requirements.txt
   set -a
   source ./.env
   set +a
   dbt debug --profiles-dir . --target neon
   dbt deps --profiles-dir . --target neon
   dbt seed --profiles-dir . --target neon
   dbt build --profiles-dir . --target neon --exclude resource_type:seed
   ```

   Load seeds before the build because the models refer to the landing
   tables through `source()`, which doesn't order their builds after the
   seeds. Seeds land in `metroeats_raw`; the star schema is in `metroeats`.
   To run the M3 queries in PostgreSQL, run
   `SET search_path TO metroeats, public;` in the same session first.

### Connect and verify Power BI

- Give a separate reporting login only `USAGE` on schema `metroeats` and
  `SELECT` on `metroeats.fct_orders`, `metroeats.dim_date`, and
  `metroeats.dim_restaurant`. Do not grant the reporting login access to the
  raw schema or customer contact fields. If privileges are granted manually,
  verify them again after dbt replaces tables.
- In Power BI Desktop, use **Get Data → PostgreSQL database → Import** with
  the same Neon host and database, encrypted connection, and reporting login.
  Import the three star tables. Relate each dimension to the order fact on
  its key (one-to-many, single direction). Filter to `Delivered` for the
  delivered-merchandise metrics.
- Publish to an authorized workspace. In semantic model settings, bind the
  PostgreSQL cloud connection under **Gateway and cloud connections** and
  enter the read-only login there if prompted. Run **Refresh now** in Service,
  check **Refresh history**, and compare a filtered month/city total to SQL.
  A direct cloud connection does not require the local gateway if Service
  can reach Neon and the model has no local sources. A successful Desktop
  refresh alone is not evidence of Service refresh.
- This workflow runs dbt manually. Power BI refresh reads the existing Neon
  tables; it does not run dbt. Schedule the two steps separately if needed
  later. Treat any existing customer snapshot as current-seed history, not
  a backfill of the customer attributes at historical order dates.
