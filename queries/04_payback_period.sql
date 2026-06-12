-- ============================================================
-- Project:          sql-ltv-roas-funnel
-- File:             04_payback_period.sql
-- Business question: When does cumulative ARPU recover CPI?
-- Business impact:  Payback period determines whether a channel can
--                   scale without tying up too much working capital.
-- Dialect:          PostgreSQL 15
-- Last updated:     2026-06-11
-- ============================================================

-- ============================================================
-- PART A - Running cumulative ARPU per paid channel
-- ============================================================

WITH channel_installs AS (
    SELECT
        channel,
        COUNT(*) AS installs
    FROM dim_users
    GROUP BY channel
),

channel_spend AS (
    SELECT
        channel,
        SUM(total_spend) AS total_spend
    FROM dim_campaigns
    GROUP BY channel
),

channel_costs AS (
    SELECT
        ci.channel,
        ci.installs,
        COALESCE(cs.total_spend, 0) AS total_spend,
        COALESCE(cs.total_spend, 0) / NULLIF(ci.installs, 0) AS cpi
    FROM channel_installs ci
    LEFT JOIN channel_spend cs
        ON cs.channel = ci.channel
    WHERE COALESCE(cs.total_spend, 0) > 0
),

daily_channel_revenue AS (
    SELECT
        u.channel,
        r.days_since_install,
        SUM(r.revenue_amount) AS revenue_on_day
    FROM dim_users u
    JOIN fct_revenue r
        ON r.user_id = u.user_id
    GROUP BY u.channel, r.days_since_install
),

running_arpu AS (
    SELECT
        d.channel,
        d.days_since_install,
        d.revenue_on_day,
        cc.installs,
        cc.cpi,
        SUM(d.revenue_on_day) OVER (
            PARTITION BY d.channel
            ORDER BY d.days_since_install
            ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW
        ) AS cumulative_revenue
    FROM daily_channel_revenue d
    JOIN channel_costs cc
        ON cc.channel = d.channel
)

SELECT
    channel,
    days_since_install,
    ROUND(cumulative_revenue / NULLIF(installs, 0), 4) AS cumulative_arpu,
    ROUND(cpi, 2) AS cpi_threshold,
    ROUND(cpi - cumulative_revenue / NULLIF(installs, 0), 4) AS gap_to_payback,
    CASE
        WHEN cumulative_revenue / NULLIF(installs, 0) >= cpi THEN 'PAID_BACK'
        ELSE 'NOT_YET'
    END AS payback_status,
    ROUND(
        cumulative_revenue / NULLIF(installs, 0) / NULLIF(cpi, 0) * 100
    , 1) AS roas_pct
FROM running_arpu
ORDER BY channel, days_since_install;

-- ============================================================
-- PART B - First observed payback day
-- Observed payback uses actual revenue-event days only.
-- ============================================================

WITH channel_installs AS (
    SELECT
        channel,
        COUNT(*) AS installs
    FROM dim_users
    GROUP BY channel
),

channel_spend AS (
    SELECT
        channel,
        SUM(total_spend) AS total_spend
    FROM dim_campaigns
    GROUP BY channel
),

channel_costs AS (
    SELECT
        ci.channel,
        ci.installs,
        COALESCE(cs.total_spend, 0) / NULLIF(ci.installs, 0) AS cpi
    FROM channel_installs ci
    LEFT JOIN channel_spend cs
        ON cs.channel = ci.channel
    WHERE COALESCE(cs.total_spend, 0) > 0
),

daily_channel_revenue AS (
    SELECT
        u.channel,
        r.days_since_install,
        SUM(r.revenue_amount) AS revenue_on_day
    FROM dim_users u
    JOIN fct_revenue r
        ON r.user_id = u.user_id
    GROUP BY u.channel, r.days_since_install
),

running_arpu AS (
    SELECT
        d.channel,
        d.days_since_install,
        cc.cpi,
        SUM(d.revenue_on_day) OVER (
            PARTITION BY d.channel
            ORDER BY d.days_since_install
            ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW
        ) / NULLIF(cc.installs, 0) AS cumulative_arpu
    FROM daily_channel_revenue d
    JOIN channel_costs cc
        ON cc.channel = d.channel
),

payback_candidates AS (
    SELECT
        channel,
        days_since_install,
        cumulative_arpu,
        cpi,
        ROW_NUMBER() OVER (
            PARTITION BY channel
            ORDER BY days_since_install
        ) AS rn
    FROM running_arpu
    WHERE cumulative_arpu >= cpi
),

last_observed AS (
    SELECT
        channel,
        MAX(cumulative_arpu) AS arpu_at_d90,
        MAX(cpi) AS cpi
    FROM running_arpu
    GROUP BY channel
)

SELECT
    channel,
    days_since_install AS observed_payback_day,
    ROUND(cumulative_arpu, 4) AS arpu_at_payback,
    ROUND(cpi, 2) AS cpi,
    ROUND(cumulative_arpu / NULLIF(cpi, 0) * 100, 1) AS roas_pct_at_payback
FROM payback_candidates
WHERE rn = 1

UNION ALL

SELECT
    lo.channel,
    NULL::INT AS observed_payback_day,
    ROUND(lo.arpu_at_d90, 4) AS arpu_at_d90,
    ROUND(lo.cpi, 2) AS cpi,
    ROUND(lo.arpu_at_d90 / NULLIF(lo.cpi, 0) * 100, 1) AS roas_pct_at_d90
FROM last_observed lo
WHERE NOT EXISTS (
    SELECT 1
    FROM payback_candidates pc
    WHERE pc.channel = lo.channel
      AND pc.rn = 1
)
ORDER BY observed_payback_day NULLS LAST;

-- ============================================================
-- PART C - Interpolated/projected payback
-- Interpolation is clearly labeled and separate from observed days.
-- ============================================================

WITH channel_installs AS (
    SELECT
        channel,
        COUNT(*) AS installs
    FROM dim_users
    GROUP BY channel
),

channel_spend AS (
    SELECT
        channel,
        SUM(total_spend) AS total_spend
    FROM dim_campaigns
    GROUP BY channel
),

channel_costs AS (
    SELECT
        ci.channel,
        ci.installs,
        COALESCE(cs.total_spend, 0) / NULLIF(ci.installs, 0) AS cpi
    FROM channel_installs ci
    LEFT JOIN channel_spend cs
        ON cs.channel = ci.channel
    WHERE COALESCE(cs.total_spend, 0) > 0
),

arpu_at_milestones AS (
    SELECT
        u.channel,
        COALESCE(SUM(r.revenue_amount)
            FILTER (WHERE r.days_since_install BETWEEN 0 AND 30), 0)
            / NULLIF(COUNT(DISTINCT u.user_id), 0) AS arpu_d30,
        COALESCE(SUM(r.revenue_amount)
            FILTER (WHERE r.days_since_install BETWEEN 0 AND 60), 0)
            / NULLIF(COUNT(DISTINCT u.user_id), 0) AS arpu_d60,
        COALESCE(SUM(r.revenue_amount)
            FILTER (WHERE r.days_since_install BETWEEN 0 AND 90), 0)
            / NULLIF(COUNT(DISTINCT u.user_id), 0) AS arpu_d90
    FROM dim_users u
    LEFT JOIN fct_revenue r
        ON r.user_id = u.user_id
    GROUP BY u.channel
)

SELECT
    am.channel,
    ROUND(am.arpu_d30, 4) AS arpu_d30,
    ROUND(am.arpu_d60, 4) AS arpu_d60,
    ROUND(am.arpu_d90, 4) AS arpu_d90,
    ROUND(cc.cpi, 2) AS cpi,
    ROUND((am.arpu_d90 - am.arpu_d60) / 30.0, 6) AS daily_arpu_rate_d60_d90,
    CASE
        WHEN am.arpu_d30 >= cc.cpi THEN 'ACHIEVED_BY_D30'
        WHEN am.arpu_d60 >= cc.cpi THEN 'ACHIEVED_BY_D60'
        WHEN am.arpu_d60 < cc.cpi
             AND am.arpu_d90 >= cc.cpi
             AND am.arpu_d90 > am.arpu_d60
            THEN CONCAT(
                '~D',
                ROUND(
                    60 + (cc.cpi - am.arpu_d60)
                    / NULLIF(am.arpu_d90 - am.arpu_d60, 0) * 30
                , 1)::TEXT,
                ' interpolated'
            )
        WHEN am.arpu_d90 < cc.cpi
             AND am.arpu_d90 > am.arpu_d60
            THEN CONCAT(
                '~D',
                (
                    90 + ROUND(
                    (cc.cpi - am.arpu_d90)
                    / NULLIF((am.arpu_d90 - am.arpu_d60) / 30.0, 0)
                    , 0)
                )::TEXT,
                ' projected'
            )
        ELSE 'NEVER under D60-D90 run rate'
    END AS estimated_payback_day
FROM arpu_at_milestones am
JOIN channel_costs cc
    ON cc.channel = am.channel
ORDER BY am.arpu_d90 DESC;
