-- ============================================================
-- Project:          sql-ltv-roas-funnel
-- File:             06_channel_roi_summary.sql
-- Business question: Given ROAS, funnel quality, and LTV curves,
--                   how should UA budget be allocated?
-- Business impact:  Combines lagging profitability metrics with
--                   leading funnel-quality indicators.
-- Dialect:          PostgreSQL 15
-- Last updated:     2026-06-11
-- ============================================================

-- ============================================================
-- PART A - Comprehensive channel scorecard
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
        COALESCE(SUM(r.revenue_amount)
            FILTER (WHERE r.days_since_install BETWEEN 0 AND 7), 0)
            / NULLIF(COUNT(DISTINCT u.user_id), 0) AS arpu_d7,
        COALESCE(SUM(r.revenue_amount)
            FILTER (WHERE r.days_since_install BETWEEN 0 AND 30), 0)
            / NULLIF(COUNT(DISTINCT u.user_id), 0) AS arpu_d30,
        COALESCE(SUM(r.revenue_amount)
            FILTER (WHERE r.days_since_install BETWEEN 0 AND 90), 0)
            / NULLIF(COUNT(DISTINCT u.user_id), 0) AS arpu_d90,
        COUNT(DISTINCT u.user_id) FILTER (WHERE r.user_id IS NOT NULL) AS payers,
        COALESCE(SUM(r.revenue_amount), 0) AS total_revenue
    FROM dim_users u
    LEFT JOIN fct_revenue r
        ON r.user_id = u.user_id
    GROUP BY u.channel
),

channel_funnel AS (
    SELECT
        u.channel,
        COUNT(DISTINCT u.user_id) AS installs,
        COUNT(DISTINCT fe.user_id)
            FILTER (WHERE fe.funnel_step = 'tutorial_complete') AS tutorial_completers,
        COUNT(DISTINCT fe.user_id)
            FILTER (WHERE fe.funnel_step = 'first_purchase') AS first_purchasers,
        COUNT(DISTINCT fe.user_id)
            FILTER (WHERE fe.funnel_step = 'second_purchase') AS repeat_buyers
    FROM dim_users u
    LEFT JOIN fct_funnel_events fe
        ON fe.user_id = u.user_id
    GROUP BY u.channel
),

scorecard AS (
    SELECT
        ci.channel,
        ci.installs,
        COALESCE(cs.total_spend, 0) AS total_spend,
        COALESCE(cs.total_spend, 0) / NULLIF(ci.installs, 0) AS cpi,
        cr.arpu_d7,
        cr.arpu_d30,
        cr.arpu_d90,
        cr.total_revenue,
        CASE
            WHEN COALESCE(cs.total_spend, 0) = 0 THEN NULL
            ELSE cr.arpu_d30 / NULLIF(COALESCE(cs.total_spend, 0) / ci.installs, 0)
        END AS roas_d30,
        CASE
            WHEN COALESCE(cs.total_spend, 0) = 0 THEN NULL
            ELSE cr.arpu_d90 / NULLIF(COALESCE(cs.total_spend, 0) / ci.installs, 0)
        END AS roas_d90,
        CASE
            WHEN COALESCE(cs.total_spend, 0) = 0 THEN NULL
            ELSE cr.arpu_d90 / NULLIF(COALESCE(cs.total_spend, 0) / ci.installs, 0)
        END AS ltv_cac_d90,
        cf.tutorial_completers::NUMERIC / NULLIF(cf.installs, 0) * 100
            AS tutorial_cvr_pct,
        cf.first_purchasers::NUMERIC / NULLIF(cf.installs, 0) * 100
            AS purchase_cvr_pct,
        cf.repeat_buyers::NUMERIC / NULLIF(cf.first_purchasers, 0) * 100
            AS repeat_buyer_pct,
        cr.payers::NUMERIC / NULLIF(ci.installs, 0) * 100
            AS payer_rate_pct
    FROM channel_installs ci
    LEFT JOIN channel_spend cs
        ON cs.channel = ci.channel
    JOIN channel_revenue cr
        ON cr.channel = ci.channel
    JOIN channel_funnel cf
        ON cf.channel = ci.channel
),

scored AS (
    SELECT
        *,
        PERCENT_RANK() OVER (
            ORDER BY CASE WHEN total_spend = 0 THEN 999 ELSE COALESCE(roas_d90, 0) END
        ) AS roas_rank,
        PERCENT_RANK() OVER (ORDER BY tutorial_cvr_pct) AS funnel_rank,
        PERCENT_RANK() OVER (ORDER BY payer_rate_pct) AS payer_rank,
        PERCENT_RANK() OVER (
            ORDER BY CASE WHEN total_spend = 0 THEN 999 ELSE COALESCE(ltv_cac_d90, 0) END
        ) AS ltv_cac_rank
    FROM scorecard
)

SELECT
    channel,
    installs,
    ROUND(cpi, 2) AS cpi,
    ROUND(arpu_d7, 4) AS arpu_d7,
    ROUND(arpu_d30, 4) AS arpu_d30,
    ROUND(arpu_d90, 4) AS arpu_d90,
    COALESCE(ROUND(roas_d30 * 100, 1)::TEXT || '%', 'organic') AS roas_d30_pct,
    COALESCE(ROUND(roas_d90 * 100, 1)::TEXT || '%', 'organic') AS roas_d90_pct,
    COALESCE(ROUND(ltv_cac_d90, 2)::TEXT, 'organic') AS ltv_cac_d90,
    ROUND(tutorial_cvr_pct, 1) AS tutorial_cvr_pct,
    ROUND(purchase_cvr_pct, 1) AS purchase_cvr_pct,
    ROUND(repeat_buyer_pct, 1) AS repeat_buyer_pct,
    ROUND(payer_rate_pct, 1) AS payer_rate_pct,
    ROUND(
        ((roas_rank * 0.40
         + funnel_rank * 0.30
         + payer_rank * 0.20
         + ltv_cac_rank * 0.10) * 100)::NUMERIC
    , 1) AS roi_score,
    CASE
        WHEN channel = 'organic' THEN 'Maximize learnings for lookalike audiences'
        WHEN COALESCE(roas_d90, 0) >= 1.0 THEN 'Scale budget'
        WHEN COALESCE(roas_d90, 0) >= 0.70 THEN 'Hold and monitor longer-window ROAS'
        WHEN COALESCE(roas_d90, 0) >= 0.40 THEN 'Reduce budget and fix creative/audience'
        ELSE 'Exit or relaunch with new creative'
    END AS budget_action
FROM scored
ORDER BY CASE WHEN channel = 'organic' THEN 999 ELSE COALESCE(roas_d90, 0) END DESC;

-- ============================================================
-- PART B - Budget reallocation simulation
-- Shift $30 from TikTok to Google while holding CPI and ARPU fixed.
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
        COALESCE(SUM(r.revenue_amount)
            FILTER (WHERE r.days_since_install BETWEEN 0 AND 90), 0)
            / NULLIF(COUNT(DISTINCT u.user_id), 0) AS arpu_d90
    FROM dim_users u
    LEFT JOIN fct_revenue r
        ON r.user_id = u.user_id
    GROUP BY u.channel
),

channel_metrics AS (
    SELECT
        ci.channel,
        ci.installs,
        cs.total_spend,
        cs.total_spend / NULLIF(ci.installs, 0) AS cpi,
        cr.arpu_d90
    FROM channel_installs ci
    JOIN channel_spend cs
        ON cs.channel = ci.channel
    JOIN channel_revenue cr
        ON cr.channel = ci.channel
),

reallocation AS (
    SELECT
        channel,
        total_spend AS current_spend,
        cpi,
        arpu_d90,
        total_spend / NULLIF(cpi, 0) AS current_installs,
        CASE
            WHEN channel = 'tiktok' THEN total_spend - 30
            WHEN channel = 'google' THEN total_spend + 30
            ELSE total_spend
        END AS new_spend
    FROM channel_metrics
)

SELECT
    channel,
    ROUND(cpi, 2) AS cpi,
    ROUND(arpu_d90, 4) AS arpu_d90,
    ROUND(current_spend, 2) AS current_spend,
    ROUND(current_installs, 1) AS current_installs,
    ROUND(new_spend, 2) AS new_spend,
    ROUND(new_spend / NULLIF(cpi, 0), 1) AS new_installs,
    ROUND(new_spend / NULLIF(cpi, 0) - current_installs, 1) AS install_delta,
    ROUND((new_spend / NULLIF(cpi, 0) - current_installs) * arpu_d90, 2)
        AS projected_revenue_delta_d90,
    CASE
        WHEN channel IN ('google', 'tiktok') THEN ROUND(
            ABS((new_spend / NULLIF(cpi, 0) - current_installs) * arpu_d90)
            / 30.0
        , 2)
        ELSE NULL
    END AS reallocation_roas
FROM reallocation
ORDER BY channel;

-- ============================================================
-- PART C - Monthly channel quality trend
-- ============================================================

WITH monthly_channel AS (
    SELECT
        u.channel,
        DATE_TRUNC('month', u.install_date)::DATE AS install_month,
        COUNT(DISTINCT u.user_id) AS installs,
        COALESCE(SUM(r.revenue_amount)
            FILTER (WHERE r.days_since_install BETWEEN 0 AND 30), 0)
            / NULLIF(COUNT(DISTINCT u.user_id), 0) AS arpu_d30
    FROM dim_users u
    LEFT JOIN fct_revenue r
        ON r.user_id = u.user_id
    GROUP BY u.channel, DATE_TRUNC('month', u.install_date)::DATE
)

SELECT
    channel,
    install_month,
    installs,
    ROUND(arpu_d30, 4) AS arpu_d30,
    ROUND(
        arpu_d30 - LAG(arpu_d30) OVER (
            PARTITION BY channel
            ORDER BY install_month
        )
    , 4) AS arpu_mom_delta,
    RANK() OVER (
        PARTITION BY install_month
        ORDER BY arpu_d30 DESC
    ) AS channel_rank_in_month
FROM monthly_channel
ORDER BY install_month, arpu_d30 DESC;
