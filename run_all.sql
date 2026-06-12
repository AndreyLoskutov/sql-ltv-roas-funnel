-- ============================================================
-- Project:   sql-ltv-roas-funnel
-- Purpose:   Load the project and run validation plus analysis queries
-- Usage:     psql -U postgres -d ltv_roas_funnel -f run_all.sql
-- ============================================================

\set ON_ERROR_STOP on

\i schema.sql
\i data.sql
\i validation.sql

\i queries/01_ltv_curves.sql
\i queries/02_roas_by_campaign.sql
\i queries/03_funnel_analysis.sql
\i queries/04_payback_period.sql
\i queries/05_revenue_cohort_matrix.sql
\i queries/06_channel_roi_summary.sql
