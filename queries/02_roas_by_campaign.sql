-- ============================================================
-- Project:          sql-ltv-roas-funnel
-- File:             02_roas_by_campaign.sql
-- Business question: Which paid campaigns and channels recover
--                   acquisition spend by D90?
-- Business impact:  ROAS is the core budget allocation signal for
--                   paid user acquisition.
-- Dialect:          PostgreSQL 15
-- Last updated:     2026-06-11
-- ============================================================

-- ============================================================
-- PART A - Campaign-level ROAS at D7, D30, D60, D90
-- ============================================================

WITH campaign_installs AS (
    SELECT
        campaign_id,
        COUNT(*) AS installs
    FROM dim_users
    WHERE campaign_id IS NOT NULL
    GROUP BY campaign_id
),

campaign_revenue AS (
    SELECT
        u.campaign_id,
        SUM(r.revenue_amount) FILTER (WHERE r.days_since_install BETWEEN 0 AND 7)
            AS revenue_d7,
        SUM(r.revenue_amount) FILTER (WHERE r.days_since_install BETWEEN 0 AND 30)
            AS revenue_d30,
        SUM(r.revenue_amount) FILTER (WHERE r.days_since_install BETWEEN 0 AND 60)
            AS revenue_d60,
        SUM(r.revenue_amount) FILTER (WHERE r.days_since_install BETWEEN 0 AND 90)
            AS revenue_d90
    FROM dim_users u
    JOIN fct_revenue r
        ON r.user_id = u.user_id
    WHERE u.campaign_id IS NOT NULL
    GROUP BY u.campaign_id
)

SELECT
    c.campaign_id,
    c.channel,
    c.campaign_name,
    c.start_date,
    c.total_spend,
    ci.installs,
    ROUND(c.total_spend / NULLIF(ci.installs, 0), 2) AS cpi,
    ROUND(COALESCE(cr.revenue_d7, 0), 2)  AS revenue_d7,
    ROUND(COALESCE(cr.revenue_d30, 0), 2) AS revenue_d30,
    ROUND(COALESCE(cr.revenue_d60, 0), 2) AS revenue_d60,
    ROUND(COALESCE(cr.revenue_d90, 0), 2) AS revenue_d90,
    ROUND(COALESCE(cr.revenue_d7, 0)  / NULLIF(c.total_spend, 0), 3) AS roas_d7,
    ROUND(COALESCE(cr.revenue_d30, 0) / NULLIF(c.total_spend, 0), 3) AS roas_d30,
    ROUND(COALESCE(cr.revenue_d60, 0) / NULLIF(c.total_spend, 0), 3) AS roas_d60,
    ROUND(COALESCE(cr.revenue_d90, 0) / NULLIF(c.total_spend, 0), 3) AS roas_d90,
    ROUND(COALESCE(cr.revenue_d30, 0) / NULLIF(c.total_spend, 0) * 100, 1)
        AS roas_d30_pct,
    ROUND(COALESCE(cr.revenue_d90, 0) / NULLIF(c.total_spend, 0) * 100, 1)
        AS roas_d90_pct,
    CASE
        WHEN COALESCE(cr.revenue_d90, 0) >= c.total_spend THEN 'PROFITABLE'
        WHEN COALESCE(cr.revenue_d90, 0) >= c.total_spend * 0.70 THEN 'NEAR_BREAKEVEN'
        ELSE 'UNDERPERFORMING'
    END AS campaign_status
FROM dim_campaigns c
JOIN campaign_installs ci
    ON ci.campaign_id = c.campaign_id
LEFT JOIN campaign_revenue cr
    ON cr.campaign_id = c.campaign_id
ORDER BY roas_d90 DESC;

-- ============================================================
-- PART B - Channel-level ROAS summary
-- Spend is aggregated from dim_campaigns before joining to users.
-- This prevents campaign spend from being multiplied by install rows.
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

channel_revenue AS (
    SELECT
        u.channel,
        SUM(r.revenue_amount) FILTER (WHERE r.days_since_install BETWEEN 0 AND 30)
            AS revenue_d30,
        SUM(r.revenue_amount) FILTER (WHERE r.days_since_install BETWEEN 0 AND 60)
            AS revenue_d60,
        SUM(r.revenue_amount) FILTER (WHERE r.days_since_install BETWEEN 0 AND 90)
            AS revenue_d90
    FROM dim_users u
    LEFT JOIN fct_revenue r
        ON r.user_id = u.user_id
    GROUP BY u.channel
)

SELECT
    ci.channel,
    ci.installs,
    ROUND(COALESCE(cs.total_spend, 0), 2) AS total_spend,
    ROUND(COALESCE(cr.revenue_d30, 0), 2) AS total_revenue_d30,
    ROUND(COALESCE(cr.revenue_d90, 0), 2) AS total_revenue_d90,
    ROUND(COALESCE(cs.total_spend, 0) / NULLIF(ci.installs, 0), 2) AS blended_cpi,
    ROUND(COALESCE(cr.revenue_d90, 0) / NULLIF(ci.installs, 0), 4) AS arpu_d90,
    CASE
        WHEN COALESCE(cs.total_spend, 0) = 0 THEN NULL
        ELSE ROUND(COALESCE(cr.revenue_d30, 0) / cs.total_spend * 100, 1)
    END AS roas_d30_pct,
    CASE
        WHEN COALESCE(cs.total_spend, 0) = 0 THEN NULL
        ELSE ROUND(COALESCE(cr.revenue_d90, 0) / cs.total_spend * 100, 1)
    END AS roas_d90_pct,
    CASE
        WHEN COALESCE(cs.total_spend, 0) = 0 THEN NULL
        ELSE ROUND(
            COALESCE(cr.revenue_d90, 0)
            / NULLIF(cs.total_spend, 0)
        , 2)
    END AS ltv_cac_ratio_d90
FROM channel_installs ci
LEFT JOIN channel_spend cs
    ON cs.channel = ci.channel
LEFT JOIN channel_revenue cr
    ON cr.channel = ci.channel
ORDER BY COALESCE(cr.revenue_d90, 0) / NULLIF(ci.installs, 0) DESC;

-- ============================================================
-- PART C - Month-over-month ROAS comparison by campaign cohort
-- ============================================================

WITH campaign_roas AS (
    SELECT
        c.campaign_id,
        c.channel,
        DATE_TRUNC('month', c.start_date)::DATE AS campaign_month,
        c.total_spend,
        COALESCE(SUM(r.revenue_amount)
            FILTER (WHERE r.days_since_install BETWEEN 0 AND 30), 0) AS revenue_d30,
        COALESCE(SUM(r.revenue_amount)
            FILTER (WHERE r.days_since_install BETWEEN 0 AND 90), 0) AS revenue_d90
    FROM dim_campaigns c
    JOIN dim_users u
        ON u.campaign_id = c.campaign_id
    LEFT JOIN fct_revenue r
        ON r.user_id = u.user_id
    GROUP BY c.campaign_id, c.channel, c.start_date, c.total_spend
),

roas_with_lag AS (
    SELECT
        campaign_id,
        channel,
        campaign_month,
        ROUND(revenue_d30 / NULLIF(total_spend, 0) * 100, 1) AS roas_d30_pct,
        ROUND(revenue_d90 / NULLIF(total_spend, 0) * 100, 1) AS roas_d90_pct,
        LAG(ROUND(revenue_d90 / NULLIF(total_spend, 0) * 100, 1))
            OVER (PARTITION BY channel ORDER BY campaign_month) AS prev_roas_d90_pct
    FROM campaign_roas
)

SELECT
    channel,
    campaign_month,
    roas_d30_pct,
    roas_d90_pct,
    prev_roas_d90_pct,
    ROUND(roas_d90_pct - COALESCE(prev_roas_d90_pct, roas_d90_pct), 1)
        AS roas_mom_change_pp,
    CASE
        WHEN prev_roas_d90_pct IS NULL THEN 'baseline'
        WHEN roas_d90_pct > prev_roas_d90_pct THEN 'improving'
        WHEN roas_d90_pct < prev_roas_d90_pct THEN 'declining'
        ELSE 'flat'
    END AS trend
FROM roas_with_lag
ORDER BY channel, campaign_month;
