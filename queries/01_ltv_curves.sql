-- ============================================================
-- Project:          sql-ltv-roas-funnel
-- File:             01_ltv_curves.sql
-- Business question: How does cumulative revenue per user grow
--                   from D0 to D90, and how do channels compare?
-- Business impact:  LTV curve shape determines payback timing and
--                   how quickly UA teams can make budget decisions.
-- Dialect:          PostgreSQL 15
-- Last updated:     2026-06-11
-- ============================================================

-- ============================================================
-- PART A - Cumulative LTV at standard milestones
-- ============================================================

WITH user_revenue AS (
    SELECT
        u.user_id,
        u.channel,
        u.install_date,
        SUM(r.revenue_amount)
            FILTER (WHERE r.days_since_install BETWEEN 0 AND 7) AS rev_d7,
        SUM(r.revenue_amount)
            FILTER (WHERE r.days_since_install BETWEEN 0 AND 14) AS rev_d14,
        SUM(r.revenue_amount)
            FILTER (WHERE r.days_since_install BETWEEN 0 AND 30) AS rev_d30,
        SUM(r.revenue_amount)
            FILTER (WHERE r.days_since_install BETWEEN 0 AND 60) AS rev_d60,
        SUM(r.revenue_amount)
            FILTER (WHERE r.days_since_install BETWEEN 0 AND 90) AS rev_d90
    FROM dim_users u
    LEFT JOIN fct_revenue r
        ON r.user_id = u.user_id
    GROUP BY u.user_id, u.channel, u.install_date
)

SELECT
    channel,
    COUNT(*) AS cohort_size,
    ROUND(SUM(COALESCE(rev_d7, 0)) / COUNT(*), 4) AS arpu_d7,
    ROUND(SUM(COALESCE(rev_d14, 0)) / COUNT(*), 4) AS arpu_d14,
    ROUND(SUM(COALESCE(rev_d30, 0)) / COUNT(*), 4) AS arpu_d30,
    ROUND(SUM(COALESCE(rev_d60, 0)) / COUNT(*), 4) AS arpu_d60,
    ROUND(SUM(COALESCE(rev_d90, 0)) / COUNT(*), 4) AS arpu_d90,
    COUNT(*) FILTER (WHERE rev_d7 > 0) AS payers_d7,
    COUNT(*) FILTER (WHERE rev_d30 > 0) AS payers_d30,
    ROUND(COUNT(*) FILTER (WHERE rev_d30 > 0)::NUMERIC / COUNT(*) * 100, 1)
        AS payer_rate_d30_pct,
    ROUND(
        SUM(COALESCE(rev_d30, 0))
        / NULLIF(COUNT(*) FILTER (WHERE rev_d30 > 0), 0)
    , 2) AS arppu_d30
FROM user_revenue
GROUP BY channel
ORDER BY arpu_d90 DESC;

-- ============================================================
-- PART B - Daily LTV curve by channel
-- ============================================================

WITH daily_channel_revenue AS (
    SELECT
        u.channel,
        r.days_since_install,
        SUM(r.revenue_amount) AS daily_revenue
    FROM dim_users u
    JOIN fct_revenue r
        ON r.user_id = u.user_id
    GROUP BY u.channel, r.days_since_install
),

channel_sizes AS (
    SELECT
        channel,
        COUNT(*) AS installs
    FROM dim_users
    GROUP BY channel
),

daily_arpu AS (
    SELECT
        d.channel,
        d.days_since_install,
        ROUND(d.daily_revenue / NULLIF(cs.installs, 0), 4) AS daily_arpu,
        ROUND(
            SUM(d.daily_revenue) OVER (
                PARTITION BY d.channel
                ORDER BY d.days_since_install
                ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW
            ) / NULLIF(cs.installs, 0)
        , 4) AS cumulative_arpu
    FROM daily_channel_revenue d
    JOIN channel_sizes cs
        ON cs.channel = d.channel
)

SELECT
    channel,
    days_since_install,
    daily_arpu,
    cumulative_arpu,
    ROUND(
        (cumulative_arpu
         - LAG(cumulative_arpu) OVER (PARTITION BY channel ORDER BY days_since_install))
        / NULLIF(
            LAG(cumulative_arpu) OVER (PARTITION BY channel ORDER BY days_since_install),
            0
        ) * 100
    , 1) AS cumulative_arpu_growth_pct
FROM daily_arpu
ORDER BY channel, days_since_install;

-- ============================================================
-- PART C - LTV by install cohort
-- ============================================================

WITH cohort_revenue AS (
    SELECT
        u.channel,
        DATE_TRUNC('month', u.install_date)::DATE AS install_month,
        u.user_id,
        COALESCE(SUM(r.revenue_amount)
            FILTER (WHERE r.days_since_install BETWEEN 0 AND 30), 0) AS rev_d30,
        COALESCE(SUM(r.revenue_amount)
            FILTER (WHERE r.days_since_install BETWEEN 0 AND 90), 0) AS rev_d90
    FROM dim_users u
    LEFT JOIN fct_revenue r
        ON r.user_id = u.user_id
    GROUP BY u.channel, DATE_TRUNC('month', u.install_date)::DATE, u.user_id
)

SELECT
    channel,
    install_month,
    COUNT(*) AS cohort_size,
    ROUND(AVG(rev_d30), 4) AS arpu_d30,
    ROUND(AVG(rev_d90), 4) AS arpu_d90,
    ROUND(AVG(rev_d30) / NULLIF(AVG(rev_d90), 0) * 100, 1)
        AS d30_as_pct_of_d90
FROM cohort_revenue
GROUP BY channel, install_month
ORDER BY channel, install_month;
