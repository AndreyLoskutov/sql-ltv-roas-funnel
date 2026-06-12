-- ============================================================
-- Project:          sql-ltv-roas-funnel
-- File:             03_funnel_analysis.sql
-- Business question: Where do users drop from install to repeat
--                   purchase, and how does that differ by channel?
-- Business impact:  Funnel conversion explains whether weak ROAS is
--                   caused by acquisition quality or product friction.
-- Dialect:          PostgreSQL 15
-- Last updated:     2026-06-11
-- ============================================================

-- ============================================================
-- PART A - Overall conversion funnel
-- ============================================================

WITH funnel_counts AS (
    SELECT
        funnel_step,
        step_order,
        COUNT(DISTINCT user_id) AS users_at_step
    FROM fct_funnel_events
    GROUP BY funnel_step, step_order
),

install_count AS (
    SELECT users_at_step AS total_installs
    FROM funnel_counts
    WHERE funnel_step = 'install'
)

SELECT
    fc.step_order,
    fc.funnel_step,
    fc.users_at_step,
    ic.total_installs,
    ROUND(fc.users_at_step::NUMERIC / NULLIF(ic.total_installs, 0) * 100, 1)
        AS pct_of_installs,
    ROUND(
        fc.users_at_step::NUMERIC
        / NULLIF(LAG(fc.users_at_step) OVER (ORDER BY fc.step_order), 0) * 100
    , 1) AS step_conversion_pct,
    LAG(fc.users_at_step) OVER (ORDER BY fc.step_order) - fc.users_at_step
        AS users_dropped
FROM funnel_counts fc
CROSS JOIN install_count ic
ORDER BY fc.step_order;

-- ============================================================
-- PART B - Funnel by channel
-- ============================================================

WITH channel_funnel AS (
    SELECT
        u.channel,
        fe.funnel_step,
        fe.step_order,
        COUNT(DISTINCT fe.user_id) AS users_at_step
    FROM fct_funnel_events fe
    JOIN dim_users u
        ON u.user_id = fe.user_id
    GROUP BY u.channel, fe.funnel_step, fe.step_order
),

channel_installs AS (
    SELECT
        channel,
        COUNT(*) AS installs
    FROM dim_users
    GROUP BY channel
)

SELECT
    cf.channel,
    cf.step_order,
    cf.funnel_step,
    cf.users_at_step,
    ci.installs AS channel_installs,
    ROUND(cf.users_at_step::NUMERIC / NULLIF(ci.installs, 0) * 100, 1)
        AS pct_of_channel,
    ROUND(
        cf.users_at_step::NUMERIC
        / NULLIF(
            LAG(cf.users_at_step) OVER (
                PARTITION BY cf.channel
                ORDER BY cf.step_order
            ),
            0
        ) * 100
    , 1) AS step_conv_pct
FROM channel_funnel cf
JOIN channel_installs ci
    ON ci.channel = cf.channel
ORDER BY cf.channel, cf.step_order;

-- ============================================================
-- PART C - Funnel pivot for reporting
-- ============================================================

WITH step_counts AS (
    SELECT
        u.channel,
        fe.funnel_step,
        COUNT(DISTINCT fe.user_id) AS users_at_step
    FROM fct_funnel_events fe
    JOIN dim_users u
        ON u.user_id = fe.user_id
    GROUP BY u.channel, fe.funnel_step
),

channel_installs AS (
    SELECT
        channel,
        COUNT(*) AS installs
    FROM dim_users
    GROUP BY channel
)

SELECT
    ci.channel,
    ci.installs,
    ROUND(MAX(CASE WHEN sc.funnel_step = 'tutorial_complete'
                   THEN sc.users_at_step END)::NUMERIC
          / NULLIF(ci.installs, 0) * 100, 1) AS tutorial_complete_pct,
    ROUND(MAX(CASE WHEN sc.funnel_step = 'first_session_end'
                   THEN sc.users_at_step END)::NUMERIC
          / NULLIF(ci.installs, 0) * 100, 1) AS first_session_end_pct,
    ROUND(MAX(CASE WHEN sc.funnel_step = 'first_purchase'
                   THEN sc.users_at_step END)::NUMERIC
          / NULLIF(ci.installs, 0) * 100, 1) AS first_purchase_pct,
    ROUND(MAX(CASE WHEN sc.funnel_step = 'second_purchase'
                   THEN sc.users_at_step END)::NUMERIC
          / NULLIF(ci.installs, 0) * 100, 1) AS second_purchase_pct,
    ROUND(MAX(CASE WHEN sc.funnel_step = 'second_purchase'
                   THEN sc.users_at_step END)::NUMERIC
          / NULLIF(MAX(CASE WHEN sc.funnel_step = 'first_purchase'
                            THEN sc.users_at_step END), 0) * 100, 1)
        AS repeat_buyer_pct
FROM channel_installs ci
LEFT JOIN step_counts sc
    ON sc.channel = ci.channel
GROUP BY ci.channel, ci.installs
ORDER BY first_purchase_pct DESC;

-- ============================================================
-- PART D - Upper-funnel campaign metrics
-- ============================================================

WITH campaign_metrics AS (
    SELECT
        c.campaign_id,
        c.channel,
        c.campaign_name,
        c.impressions,
        c.clicks,
        COUNT(u.user_id) AS installs,
        c.total_spend
    FROM dim_campaigns c
    LEFT JOIN dim_users u
        ON u.campaign_id = c.campaign_id
    GROUP BY
        c.campaign_id,
        c.channel,
        c.campaign_name,
        c.impressions,
        c.clicks,
        c.total_spend
)

SELECT
    campaign_id,
    channel,
    campaign_name,
    impressions,
    clicks,
    installs,
    total_spend,
    ROUND(clicks::NUMERIC / NULLIF(impressions, 0) * 100, 2) AS ctr_pct,
    ROUND(installs::NUMERIC / NULLIF(clicks, 0) * 100, 2)
        AS click_to_install_cvr_pct,
    ROUND(installs::NUMERIC / NULLIF(impressions, 0) * 1000, 2)
        AS installs_per_1000_impressions,
    ROUND(total_spend / NULLIF(clicks, 0), 4) AS cpc,
    ROUND(total_spend / NULLIF(installs, 0), 2) AS cpi
FROM campaign_metrics
ORDER BY click_to_install_cvr_pct DESC;
