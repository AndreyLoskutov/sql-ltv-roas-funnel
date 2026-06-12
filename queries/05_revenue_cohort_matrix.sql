-- ============================================================
-- Project:          sql-ltv-roas-funnel
-- File:             05_revenue_cohort_matrix.sql
-- Business question: How does cohort revenue evolve over time,
--                   and how concentrated is monetization?
-- Business impact:  Cohort matrices reveal LTV quality shifts and
--                   whether acquisition is finding high-value users.
-- Dialect:          PostgreSQL 15
-- Last updated:     2026-06-11
-- ============================================================

-- ============================================================
-- PART A - Channel x install-month revenue matrix
-- ============================================================

WITH cohort_base AS (
    SELECT
        u.user_id,
        u.channel,
        DATE_TRUNC('month', u.install_date)::DATE AS install_month,
        COALESCE(SUM(r.revenue_amount)
            FILTER (WHERE r.days_since_install BETWEEN 0 AND 7), 0) AS rev_d7,
        COALESCE(SUM(r.revenue_amount)
            FILTER (WHERE r.days_since_install BETWEEN 0 AND 14), 0) AS rev_d14,
        COALESCE(SUM(r.revenue_amount)
            FILTER (WHERE r.days_since_install BETWEEN 0 AND 30), 0) AS rev_d30,
        COALESCE(SUM(r.revenue_amount)
            FILTER (WHERE r.days_since_install BETWEEN 0 AND 60), 0) AS rev_d60,
        COALESCE(SUM(r.revenue_amount)
            FILTER (WHERE r.days_since_install BETWEEN 0 AND 90), 0) AS rev_d90
    FROM dim_users u
    LEFT JOIN fct_revenue r
        ON r.user_id = u.user_id
    GROUP BY u.user_id, u.channel, DATE_TRUNC('month', u.install_date)::DATE
)

SELECT
    channel,
    install_month,
    COUNT(*) AS cohort_size,
    ROUND(AVG(rev_d7), 4) AS arpu_d7,
    ROUND(AVG(rev_d14), 4) AS arpu_d14,
    ROUND(AVG(rev_d30), 4) AS arpu_d30,
    ROUND(AVG(rev_d60), 4) AS arpu_d60,
    ROUND(AVG(rev_d90), 4) AS arpu_d90,
    ROUND(AVG(rev_d7), 4) AS incremental_d0_d7,
    ROUND(AVG(rev_d30 - rev_d7), 4) AS incremental_d8_d30,
    ROUND(AVG(rev_d60 - rev_d30), 4) AS incremental_d31_d60,
    ROUND(AVG(rev_d90 - rev_d60), 4) AS incremental_d61_d90,
    ROUND(AVG(rev_d7) / NULLIF(AVG(rev_d90), 0) * 100, 1) AS d7_pct_of_d90,
    RANK() OVER (PARTITION BY channel ORDER BY AVG(rev_d90) DESC) AS d90_arpu_rank
FROM cohort_base
GROUP BY channel, install_month
ORDER BY channel, install_month;

-- ============================================================
-- PART B - All-channel cohort matrix
-- ============================================================

WITH all_cohorts AS (
    SELECT
        DATE_TRUNC('month', u.install_date)::DATE AS install_month,
        u.user_id,
        COALESCE(SUM(r.revenue_amount)
            FILTER (WHERE r.days_since_install BETWEEN 0 AND 30), 0) AS rev_d30,
        COALESCE(SUM(r.revenue_amount)
            FILTER (WHERE r.days_since_install BETWEEN 0 AND 60), 0) AS rev_d60,
        COALESCE(SUM(r.revenue_amount)
            FILTER (WHERE r.days_since_install BETWEEN 0 AND 90), 0) AS rev_d90
    FROM dim_users u
    LEFT JOIN fct_revenue r
        ON r.user_id = u.user_id
    GROUP BY DATE_TRUNC('month', u.install_date)::DATE, u.user_id
)

SELECT
    install_month,
    COUNT(*) AS total_installs,
    ROUND(AVG(rev_d30), 4) AS blended_arpu_d30,
    ROUND(AVG(rev_d60), 4) AS blended_arpu_d60,
    ROUND(AVG(rev_d90), 4) AS blended_arpu_d90,
    ROUND(SUM(rev_d90), 2) AS total_cohort_revenue_d90,
    ROUND(
        AVG(rev_d90) - LAG(AVG(rev_d90)) OVER (ORDER BY install_month)
    , 4) AS arpu_d90_mom_delta,
    ROUND(COUNT(*) FILTER (WHERE rev_d30 > 0)::NUMERIC / COUNT(*) * 100, 1)
        AS payer_pct_d30
FROM all_cohorts
GROUP BY install_month
ORDER BY install_month;

-- ============================================================
-- PART C - Revenue concentration / whale analysis
-- ============================================================

WITH user_revenue AS (
    SELECT
        u.user_id,
        u.channel,
        COALESCE(SUM(r.revenue_amount), 0) AS lifetime_revenue
    FROM dim_users u
    LEFT JOIN fct_revenue r
        ON r.user_id = u.user_id
    GROUP BY u.user_id, u.channel
),

revenue_deciles AS (
    SELECT
        user_id,
        channel,
        lifetime_revenue,
        NTILE(10) OVER (ORDER BY lifetime_revenue DESC, user_id) AS revenue_decile,
        PERCENT_RANK() OVER (ORDER BY lifetime_revenue) AS revenue_percentile
    FROM user_revenue
)

SELECT
    CASE
        WHEN revenue_decile = 1 THEN 'Top 10%'
        ELSE 'Bottom 90%'
    END AS user_segment,
    COUNT(*) AS user_count,
    ROUND(SUM(lifetime_revenue), 2) AS segment_revenue,
    ROUND(
        SUM(lifetime_revenue) / NULLIF(SUM(SUM(lifetime_revenue)) OVER (), 0) * 100
    , 1) AS pct_of_total_revenue,
    ROUND(AVG(lifetime_revenue), 4) AS avg_ltv_per_user,
    ROUND(MAX(lifetime_revenue), 2) AS max_ltv
FROM revenue_deciles
GROUP BY CASE WHEN revenue_decile = 1 THEN 'Top 10%' ELSE 'Bottom 90%' END
ORDER BY avg_ltv_per_user DESC;

-- ============================================================
-- PART D - Revenue heatmap by channel and days since install
-- Denominators are pre-aggregated to avoid multiplying revenue rows.
-- ============================================================

WITH channel_sizes AS (
    SELECT
        channel,
        COUNT(*) AS installs
    FROM dim_users
    GROUP BY channel
),

channel_daily_rev AS (
    SELECT
        u.channel,
        r.days_since_install,
        SUM(r.revenue_amount) AS total_revenue,
        COUNT(DISTINCT u.user_id) AS paying_users
    FROM dim_users u
    JOIN fct_revenue r
        ON r.user_id = u.user_id
    GROUP BY u.channel, r.days_since_install
)

SELECT
    cdr.channel,
    cdr.days_since_install,
    ROUND(cdr.total_revenue, 2) AS revenue_on_day,
    cdr.paying_users,
    ROUND(cdr.paying_users::NUMERIC / NULLIF(cs.installs, 0) * 100, 1)
        AS payer_pct_of_channel,
    ROUND(
        cdr.total_revenue
        / NULLIF(SUM(cdr.total_revenue) OVER (PARTITION BY cdr.channel), 0) * 100
    , 1) AS pct_of_channel_revenue,
    ROUND(
        SUM(cdr.total_revenue) OVER (
            PARTITION BY cdr.channel
            ORDER BY cdr.days_since_install
            ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW
        )
        / NULLIF(SUM(cdr.total_revenue) OVER (PARTITION BY cdr.channel), 0) * 100
    , 1) AS cumulative_pct_of_ltv
FROM channel_daily_rev cdr
JOIN channel_sizes cs
    ON cs.channel = cdr.channel
ORDER BY cdr.channel, cdr.days_since_install;
