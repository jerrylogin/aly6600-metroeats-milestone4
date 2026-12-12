# MetroEats Marketplace Analytics

**ALY6600 Final Project · Milestone 4 · Jerry Sun**

MetroEats operations needs to know where delivered merchandise is changing, which restaurants drive the change, and whether to investigate order volume or order size. The project turns the course's order extracts into a dbt star schema and a Power BI report. DuckDB is the reproducible local target; Neon PostgreSQL hosts the same model for the report.

## Presentation and dashboard submission

[Watch the MetroEats screencast on SharePoint](https://northeastern-my.sharepoint.com/:v:/g/personal/sun_changr_northeastern_edu/IQB-n3ZHYk7cS6W5kuk3sV2gAT3kwoYvZYIpKVsOSbqfEDA?nav=eyJyZWZlcnJhbEluZm8iOnsicmVmZXJyYWxBcHAiOiJPbmVEcml2ZUZvckJ1c2luZXNzIiwicmVmZXJyYWxBcHBQbGF0Zm9ybSI6IldlYiIsInJlZmVycmFsTW9kZSI6InZpZXciLCJyZWZlcnJhbFZpZXciOiJNeUZpbGVzTGlua0NvcHkifX0&e=OKpuTR). Sign in with a Northeastern University account. The current viewing link expires December 31, 2026.

The dashboard is submitted as two Power BI Desktop screenshots: [Marketplace overview](submission/dashboard/MetroEats-M4-Overview.png) and [Austin November–December comparison](submission/dashboard/MetroEats-M4-Austin-Nov-Dec.png).

## Run from a fresh clone

The local path needs Git, Python, and internet access for the pinned Python dependencies and dbt package. It requires no database account. The commands below are for Bash or zsh on macOS/Linux; the clean-clone check used Python 3.14.6 on macOS. Clone with a GitHub account that has access to this private repository.

```bash
git clone https://github.com/jerrylogin/aly6600-metroeats-milestone4.git
cd aly6600-metroeats-milestone4
python3 -m venv .venv
./.venv/bin/python -m pip install -r requirements.txt
./.venv/bin/dbt debug --profiles-dir .
./.venv/bin/dbt deps --profiles-dir .
./.venv/bin/dbt seed --profiles-dir .
./.venv/bin/dbt build --profiles-dir . --exclude resource_type:seed
./.venv/bin/dbt docs generate --profiles-dir .
```

Use the virtual environment's dbt binary so another installed dbt version cannot override the project pins. Seeds must run first: the staging models reference the landing tables with `source()`, not `ref()` to a seed. The default `dev` target writes `metroeats.duckdb` in this directory with landing tables in `main_raw` and the modeled tables in `main`. A clean run produces 5 seeds, 14 models, 1 snapshot, and **51 passing data tests**. `dbt build` reports 66 passes because it counts models and the snapshot as well as tests.

To browse the generated model catalog and lineage locally, run `./.venv/bin/dbt docs serve --profiles-dir .` and open the local address printed by dbt. To explore the marts, open `metroeats.duckdb` in a DuckDB client and run the [analytical queries](submission/7_analytical_queries.sql).

## Data sources and profiling

The five inputs in [seeds/](seeds/) are unchanged copies of the ALY6600 MetroEats final-project `fp_*.csv` extracts, with the filename prefix removed. The repository contains the full course extracts needed for the build; it does not ingest from a live marketplace.

| Seed | Source grain | Rows |
| --- | --- | ---: |
| `orders.csv` | One row per order line, with repeated order headers | 5,011 |
| `customers.csv` | One current row per customer | 200 |
| `restaurants.csv` | One current row per restaurant | 42 |
| `menu_items.csv` | One row per menu item and its catalog assignment | 150 |
| `drivers.csv` | One current row per driver | 30 |

The extract covers **January 1, 2024 through February 4, 2025** and contains **2,600 orders** (2,303 delivered and 297 cancelled). Three profiling decisions carried forward into the star:

- **Order tips repeat across lines.** A raw sum gives $12,702.50; one tip per order gives $6,587.50 across all statuses. The star stores tips on the order fact only.
- **There is no stable natural line key.** An item can appear more than once within an order. The intermediate layer assigns `line_no` within each order, and the line fact keeps the transaction price rather than the catalog list price.
- **Order and catalog restaurant assignments conflict.** The order restaurant drives merchant and city reporting. The catalog assignment stays on the menu dimension, and the line fact flags mismatches.

Milestone 1 normalized shared entities to reduce update anomalies. Milestone 2 used analytical SQL to answer questions such as merchant ranking and monthly movement. Milestone 3 rebuilt those analyses around two fact grains and conformed dimensions. Milestone 4 adds the cloud target and uses the order star for the report.

## Dimensional model

| Mart | Grain and use |
| --- | --- |
| `fct_orders` | One row per order. Holds order status, tip, merchandise summed from lines, line counts, and known-discount totals. The Power BI report uses this fact. |
| `fct_order_lines` | One row per line. Holds item quantity, transaction unit price, line merchandise, discount, estimated commission, and the restaurant/item conflict flag. |
| `dim_date` | One row per calendar day, with month, quarter, day-of-week, and weekend attributes. |
| `dim_restaurant` | One row per restaurant, with city, cuisine, commission rate, and current status. |
| `dim_customer` | One row per observed customer version, with a versioned surrogate key and validity timestamps. |
| `dim_menu_item` | One row per catalog item, with category, list price, and catalog restaurant. Only the line fact has an item key. |
| `dim_driver` | One row per driver, with region, vehicle, and current status. |

Both facts share the date, restaurant, customer, and driver dimensions. `order_id` connects their business grains when needed: aggregate lines to orders before combining line metrics with order tips. Do not put a fact-to-fact relationship in the Power BI model. The star deliberately flattens geography onto the customer and restaurant dimensions so analysts do not need the 3NF ZIP join.

![Milestone 3 star schema ERD](submission/2_Star_Schema_ERD.png)

### Slowly changing dimensions

- **Type 2:** Customer city, state, ZIP, and loyalty tier. A change can affect regional or loyalty-segment comparisons. `customers_snapshot` uses the `check` strategy because the extract lacks a reliable `updated_at`. The snapshot compares raw source values before cleanup so changing a dbt cleaning rule does not itself trigger a new version. The check list also includes email and phone, so a contact-only change can create a snapshot version even though the design treats contact corrections as Type 1 for analytics. Customer names are intended as Type 1 corrections; name-only changes do not trigger a version in this snapshot.
- **Type 1:** Merchant, driver, and catalog attributes are modeled as current values. If effective-dated feeds become available, restaurant commission and active status, driver status, and item category are candidates for Type 2.
- **Type 0:** Customer signup date and calendar attributes are treated as immutable.

**Implemented versus intended:** A new snapshot starts recording changes at run time. The initial extract is current-state only. Both facts join the customer's `is_current = 'Y'` row; they do not perform order-date validity lookups. An existing order can therefore inherit the newest customer geography after a rebuild. Point-in-time reporting would require effective-dated source history and a validity-window join.

## dbt pipeline and testing

1. **Seeds and sources:** Load the CSVs as landing tables. The `raw` source names and checks give staging and the snapshot a consistent starting point.
2. **Staging views:** Standardize names, types, case, and blanks. Preserve line grain and the transaction price.
3. **Intermediate views:** `int_order_headers` groups to one row per order, keeping one tip and summing merchandise. `int_order_lines` assigns line numbers and separates item-level attributes.
4. **Snapshot and marts:** `customers_snapshot` branches directly from the raw customer source. dbt builds the date and business dimensions and the two fact tables; those marts have the keys and measures used downstream.

![dbt lineage from milestone 3; run dbt docs generate to rebuild the current catalog](submission/8_dbt_dag.png)

**Testing strategy:** 49 generic data tests check source and mart keys, required values, selected foreign-key relationships, and domains such as order status and loyalty tier. Two SQL assertions check [line total = unit price × quantity](tests/assert_line_total_matches_price_qty.sql) and [order merchandise and line counts match the line fact](tests/assert_order_merchandise_matches_lines.sql). These are checks on specific assumptions; the suite does not establish that every business field is correct. The clean DuckDB build passed all 51 tests; the Neon target was also built and tested for this project. The [original test screenshot](submission/9_dbt_tests_pass.png) is Milestone 3 evidence.

## Power BI dashboard

**Marketplace performance** imports `metroeats.fct_orders`, `metroeats.dim_date`, and `metroeats.dim_restaurant` from Neon. It does not read the raw or line tables. `date_key` and `restaurant_key` each filter the order fact from the one side of an active, single-direction relationship. **Restaurant city** comes from `dim_restaurant[city]`; **Order month** is a year-month label from `dim_date[date_day]`. City is the restaurant's city, not the customer's.

| Business question | View |
| --- | --- |
| How does delivered merchandise trend by month? | Monthly line chart with delivered merchandise and order counts. |
| Which restaurants contribute the most? | Top 10 restaurant ranking by delivered merchandise for the selected slice. |
| Is the change order volume or order size? | Monthly table comparing delivered order count, average, median, and merchandise. |

The KPI cards show delivered orders, delivered merchandise, and average merchandise per delivered order. With both slicers cleared, the expected values are **2,303 orders · $161,092.46 merchandise · $69.95 per order**.

[Open the full-size overview screenshot](submission/dashboard/MetroEats-M4-Overview.png)

![Marketplace performance report with all cities and months selected](submission/dashboard/MetroEats-M4-Overview.png)

### Austin: December's spike came from a few large orders

Select **Austin** and leave Order month on **All** to compare November and December 2024 side by side.

| Month | Delivered orders | Merchandise | Average per order | Median per order |
| --- | ---: | ---: | ---: | ---: |
| November 2024 | 43 | $1,358.38 | $31.59 | $28.92 |
| December 2024 | 41 | $6,284.05 | $153.27 | $31.94 |

December merchandise was **4.63×** November's even though delivered order count fell. The median stayed near $30. The three largest December orders contributed **$4,959.61 (78.9%)** of that month's merchandise. Investigate whether those orders are recurring before raising the Austin forecast. Use the December month filter to see which restaurants drove that month's total. The Austin demo note is a fixed annotation based on a SQL check; it is not recalculated when slicers change.

[Open the Austin screenshot](submission/dashboard/MetroEats-M4-Austin-Nov-Dec.png)

<details>
<summary>SQL check for the Austin result</summary>

```sql
WITH ranked AS (
    SELECT CAST(DATE_TRUNC('month', d.date_day) AS DATE) AS order_month,
           f.merchandise_total,
           ROW_NUMBER() OVER (
               PARTITION BY DATE_TRUNC('month', d.date_day)
               ORDER BY f.merchandise_total DESC, f.order_id
           ) AS order_rank
    FROM fct_orders AS f
    JOIN dim_date AS d USING (date_key)
    JOIN dim_restaurant AS r USING (restaurant_key)
    WHERE f.order_status = 'Delivered'
      AND r.city = 'Austin'
      AND d.date_day >= DATE '2024-11-01'
      AND d.date_day < DATE '2025-01-01'
)
SELECT order_month,
       COUNT(*) AS delivered_orders,
       SUM(merchandise_total) AS merchandise,
       ROUND(AVG(merchandise_total), 2) AS average_order,
       ROUND(CAST(PERCENTILE_CONT(0.5) WITHIN GROUP (ORDER BY merchandise_total)
                  AS DECIMAL(18, 4)), 2) AS median_order,
       ROUND(100.0 * SUM(CASE WHEN order_rank <= 3 THEN merchandise_total ELSE 0 END)
             / NULLIF(SUM(merchandise_total), 0), 1) AS top_three_pct
FROM ranked
GROUP BY order_month
ORDER BY order_month;
```

</details>

## Optional: rebuild in Neon and connect Power BI

1. In Neon, use a dedicated coursework database or branch. From **Connect**, turn off connection pooling and use the direct hostname. The dbt login needs permission to create schemas and manage its own objects. Only load data you have permission to store there.
2. Copy [`.env.example`](.env.example) to `.env` and fill in the host (not a connection URL), database, user, and password. Keep `.env` out of Git. The profile uses `verify-full` to verify the certificate and hostname.

   ```bash
   set -a
   source ./.env
   set +a
   ./.venv/bin/dbt debug --profiles-dir . --target neon
   ./.venv/bin/dbt deps --profiles-dir . --target neon
   ./.venv/bin/dbt seed --profiles-dir . --target neon
   ./.venv/bin/dbt build --profiles-dir . --target neon --exclude resource_type:seed
   ```

   If certificate verification fails, check that `DBT_NEON_HOST` exactly matches the direct hostname first. On the tested Mac, pointing libpq to a trusted CA bundle restored verification: `export DBT_NEON_SSL_ROOT_CERT="$(./.venv/bin/python -m certifi)"`. Retry `dbt debug` with TLS verification still enabled. Neon seeds land in `metroeats_raw` and marts in `metroeats`. To run the example SQL in PostgreSQL, run `SET search_path TO metroeats, public;` in the same session first. The [Milestone 3 analytical queries](submission/7_analytical_queries.sql) were also verified on the local DuckDB target.
3. For BI, create a separate read-only login with `USAGE` on `metroeats` and `SELECT` on the three report tables. Do not grant raw-schema access. A table rebuild may require reapplying grants. In Windows Power BI Desktop, use the [PostgreSQL connector](https://learn.microsoft.com/power-query/connectors/postgresql) in **Import** mode and use an encrypted connection. Load the three marts and set up the two relationships described above. Use a `yyyy-MM` label for Order month and count rows, sum merchandise, divide by order count, and take the median of merchandise at order grain, all for `order_status = 'Delivered'`. Use those measures for the cards and visuals above, then compare with the unfiltered KPIs and the Austin SQL check.
4. **Verification:** Desktop refresh and report filters were verified. Screenshots are the dashboard deliverable; Power BI Service deployment is outside this submission.

## Assumptions and limitations

- **Merchandise is not platform revenue or profit.** It is transaction price × quantity, summed across lines. The report excludes cancelled orders and does not subtract discounts or add tips. There are 782 lines with unknown discounts; the known-discount rollup is not a complete discount total.
- **February 2025 is partial through February 4.** Its total should not be compared with a full month's total as a decline. The fixed calendar bounds in `dim_date` also need updating if new data extends the extract.
- **Merchant attribution is a reporting rule.** 4,883 of 5,011 lines disagree with the catalog restaurant assignment. Attribution follows the order-side restaurant and is not proof that the catalog is correct. Escalate the mismatch to the source owner before using the mart for settlements or merchant payouts.
- **History and refresh are limited.** Customer snapshot times reflect when changes were observed. A fresh Neon build does not copy DuckDB snapshot history. Driver and restaurant status, commission rates, and catalog classifications are current-state values; the course data cannot establish their historical values. No live extraction or production orchestration is included.
- **Keep the extracts private.** Input files contain contact fields, regardless of whether they represent real people. Avoid publishing them or sharing a dashboard connection with access to the raw schema.

## Design trail and supporting evidence

| Artifact | What it documents |
| --- | --- |
| [Kimball four-step design](submission/1_Kimball_Four_Step.docx) | Business process, grains, dimensions, and fact additivity. |
| [SCD decision table](submission/3_SCD_Decisions.docx) | Attribute-by-attribute choices and the Austin-to-Round Rock scenario. |
| [Dimensional modeling Q&A](submission/4_Dimensional_Modeling_QA.docx) | Tip double-counting, Type 2 tradeoffs, 3NF versus star, and a proposed CLV extension. |
| [Evolution note](submission/5_Evolution_Note.docx) | How profiling and prior SQL decisions changed the final model. |
| [Illustrative star schema DDL](submission/6_create_star_schema.sql) | Milestone 3 SQL design; dbt creates the runnable marts. |
| [Analytical SQL](submission/7_analytical_queries.sql) | Window-function examples: [90-day restaurant ranking](submission/10_query_q1_ranking.png), [monthly movement and YTD](submission/10_query_q2_running_total.png), and [next delivered order for Gold customers](submission/10_query_q3_lead.png). |
