# sql-ltv-roas-funnel

![PostgreSQL](https://img.shields.io/badge/PostgreSQL-15-336791?logo=postgresql&logoColor=white)
![SQL](https://img.shields.io/badge/SQL-Advanced-4479A1)
![Domain](https://img.shields.io/badge/Domain-Mobile_Gaming_UA-FF6B35)
![Status](https://img.shields.io/badge/Status-Portfolio_Case_Study-brightgreen)

## Author

Created by **Andrey Loskutov**

- GitHub: [andreyloskutov](https://github.com/andreyloskutov)
- LinkedIn: [Andrey Loskutov](https://www.linkedin.com/in/andreyloskutov/)

## Project Summary

This is an end-to-end SQL portfolio project for mobile gaming user acquisition analytics. It measures user lifetime value (LTV), return on ad spend (ROAS), funnel conversion, payback timing, revenue concentration, and budget reallocation opportunities using only PostgreSQL.

The dataset is fully synthetic: 120 users, 4 acquisition channels, 6 paid campaigns, and D0-D90 revenue events. The scenario is inspired by common mobile gaming UA workflows, but it does not use real company, user, or campaign data.

## Business Problem

A UA team needs to decide which acquisition channels deserve more budget. Install volume alone is not enough: a cheap campaign can bring low-quality users, while a higher-CPI campaign can still be profitable if users retain and monetize.

This project answers:

- Which channels generate the highest D90 ARPU and ROAS?
- Which paid channels recover CPI, and when?
- Where do users drop from install to repeat purchase?
- How concentrated is revenue among high-LTV users?
- What happens if budget shifts from a weak channel to a stronger one?

## Key Findings

| Channel | D90 ARPU | D90 ROAS | LTV:CAC | Recommendation |
|---|---:|---:|---:|---|
| organic | $6.49 | n/a | n/a | Use as quality benchmark |
| google | $3.79 | 108.3% | 1.08 | Scale cautiously |
| meta | $2.49 | 59.4% | 0.59 | Reduce or hold for longer-window testing |
| tiktok | $0.70 | 24.9% | 0.25 | Exit or relaunch with new creative |

For paid channels in this project, D90 ROAS and D90 LTV:CAC are algebraically equivalent at channel level: total D90 revenue / total spend = D90 ARPU / blended CPI. Both are shown because business teams usually read ROAS while analytics teams often discuss LTV:CAC.

Additional findings:

- Google reaches observed payback by D90; linear interpolation between D60 and D90 estimates payback around D72.5.
- Meta remains below breakeven by D90 and projects to about D244 if the D60-D90 revenue rate continues.
- TikTok revenue is flat after D30, so there is no payback path under the observed run rate.
- The largest funnel loss is tutorial_start to tutorial_complete: 47 of 120 users drop before completing the tutorial.
- Top 10% of users generate 78.1% of total D90 revenue, showing a strong high-LTV user concentration pattern.
- Moving $30 of spend from TikTok to Google projects about +$25.03 in net D90 revenue in this synthetic dataset.

## Repository Structure

```text
sql-ltv-roas-funnel/
|-- schema.sql                         # Tables, constraints, indexes, analytics view
|-- data.sql                           # Synthetic users, campaigns, revenue, funnel events
|-- validation.sql                     # Reproducibility and data-quality checks
|-- run_all.sql                        # Loads schema/data and runs all analysis scripts
|-- docker-compose.yml                 # PostgreSQL 15 local environment
|-- LICENSE                            # MIT license
|-- queries/
|   |-- 01_ltv_curves.sql              # ARPU and LTV curves
|   |-- 02_roas_by_campaign.sql        # Campaign/channel ROAS and LTV:CAC
|   |-- 03_funnel_analysis.sql         # Funnel conversion and upper-funnel metrics
|   |-- 04_payback_period.sql          # Observed and interpolated payback
|   |-- 05_revenue_cohort_matrix.sql   # Cohort matrix and whale analysis
|   |-- 06_channel_roi_summary.sql     # Final scorecard and budget simulation
|-- results/
|   |-- sample_output.md               # Annotated output from the corrected SQL logic
```

## Data Model

```text
dim_campaigns
  campaign_id PK
  channel
  campaign_name
  start_date, end_date
  total_spend, impressions, clicks

dim_users
  user_id PK
  install_date
  channel
  campaign_id FK to dim_campaigns
  platform, country

fct_revenue
  revenue_id PK
  user_id FK to dim_users
  revenue_date
  revenue_amount
  revenue_type
  days_since_install

fct_funnel_events
  event_id PK
  user_id FK to dim_users
  event_date
  funnel_step
  step_order
```

The model includes constraints for valid channels, platforms, revenue types, funnel steps, nonnegative spend/impressions/clicks, and one funnel event per user per step.

## Visual Data Model

```mermaid
erDiagram
    dim_campaigns ||--o{ dim_users : attributes
    dim_users ||--o{ fct_revenue : generates
    dim_users ||--o{ fct_funnel_events : completes

    dim_campaigns {
        varchar campaign_id PK
        varchar channel
        varchar campaign_name
        date start_date
        date end_date
        numeric total_spend
        int impressions
        int clicks
    }

    dim_users {
        varchar user_id PK
        date install_date
        varchar channel
        varchar campaign_id FK
        varchar platform
        varchar country
    }

    fct_revenue {
        bigint revenue_id PK
        varchar user_id FK
        date revenue_date
        numeric revenue_amount
        varchar revenue_type
        int days_since_install
    }

    fct_funnel_events {
        bigint event_id PK
        varchar user_id FK
        date event_date
        varchar funnel_step
        int step_order
    }
```

## SQL Techniques Demonstrated

| Technique | Example use |
|---|---|
| CTE-based transformations | Breaks each analysis into readable business steps |
| `FILTER (WHERE ...)` | ARPU and ROAS at D7/D30/D60/D90 milestones |
| Window functions | Running ARPU, `LAG`, `RANK`, `PERCENT_RANK`, `NTILE` |
| Conditional aggregation | Funnel pivots and scorecard metrics |
| Safe division with `NULLIF` | Prevents divide-by-zero errors |
| Pre-aggregated spend CTEs | Avoids campaign spend fanout after user joins |
| Data validation SQL | Confirms row counts, spend, revenue, funnel monotonicity |
| Scenario simulation | Models a spend shift from TikTok to Google |

## How To Run

### Option 1: Docker Compose

```bash
docker compose up -d
docker compose exec postgres psql -U postgres -d ltv_roas_funnel -f run_all.sql
```

### Option 2: Local PostgreSQL

```bash
createdb ltv_roas_funnel
psql -d ltv_roas_funnel -f run_all.sql
```

Run one query at a time:

```bash
psql -d ltv_roas_funnel -f queries/01_ltv_curves.sql
psql -d ltv_roas_funnel -f queries/06_channel_roi_summary.sql
```

## Validation

`validation.sql` returns a single validation report with `check_name`, `dimension`, `actual_value`, `expected_value`, and `status` (`PASS` or `FAIL`). It checks:

- 120 users loaded
- 6 paid campaigns loaded
- 30 users per acquisition channel
- 15 installs per paid campaign
- Spend aggregated from `dim_campaigns` only
- Revenue and ARPU by channel
- Funnel counts decline monotonically
- First purchasers are a subset of first-session completers
- `v_user_campaign` returns exactly one row per user
- Campaign channel matches user attribution channel

These checks are included in `run_all.sql`.

## Portfolio Relevance

This project is designed for Data Analyst, BI Analyst, Marketing Analyst, and Analytics Engineer roles. It shows the ability to:

- Translate a business decision into analytical SQL
- Design a clean dimensional model for marketing analytics
- Avoid common join and aggregation errors
- Build reproducible analysis from schema to final recommendation
- Communicate findings in a hiring-manager-friendly way

## Limitations

- The data is synthetic and intentionally small for reviewability.
- Attribution is simplified to last-touch campaign attribution.
- Revenue is measured only through D90.
- Real mobile UA would also need incrementality, geo/platform segmentation, SKAN/MMP constraints, creative fatigue, and confidence intervals.
- The reallocation simulation assumes CPI and ARPU remain stable as spend changes.

## License

This project is licensed under the MIT License.
