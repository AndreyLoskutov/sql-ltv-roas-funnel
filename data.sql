-- ============================================================
-- Project:   sql-ltv-roas-funnel
-- Purpose:   Synthetic seed data for LTV, ROAS, and funnel analysis
-- Security:  Fully synthetic. No real users, campaigns, or PII.
-- Dialect:   PostgreSQL 15
-- Created:   2026-05-22
-- ============================================================

-- Data design summary:
--   120 users across 4 channels, 30 users per channel.
--   Paid channels have two campaigns each: January and February.
--   Revenue is intentionally uneven to mimic mobile gaming monetization:
--   a small number of high-LTV users drive most revenue.
--
-- Channel story:
--   organic: highest LTV, no media spend
--   google: profitable by D90, with late revenue growth
--   meta: below breakeven by D90, with slow long-tail revenue
--   tiktok: low CPI but weak payer quality and flat post-D30 revenue

-- ============================================================
-- PART 1 - dim_campaigns (6 paid campaigns)
-- ============================================================
INSERT INTO dim_campaigns
    (campaign_id, channel, campaign_name, start_date, end_date,
     total_spend, impressions, clicks)
VALUES
    ('g_camp_jan', 'google', 'Google UAC - Jan 2023 - Casual Mid-Core',
     '2023-01-02', '2023-01-31', 52.50, 3500, 90),
    ('g_camp_feb', 'google', 'Google UAC - Feb 2023 - Casual Mid-Core',
     '2023-02-06', '2023-02-28', 52.50, 3600, 92),
    ('m_camp_jan', 'meta', 'Meta Advantage+ - Jan 2023 - Lookalike 2pct',
     '2023-01-02', '2023-01-31', 63.00, 5200, 84),
    ('m_camp_feb', 'meta', 'Meta Advantage+ - Feb 2023 - Lookalike 2pct',
     '2023-02-06', '2023-02-28', 63.00, 5100, 80),
    ('t_camp_jan', 'tiktok', 'TikTok App Ads - Jan 2023 - Interest Gaming',
     '2023-01-02', '2023-01-31', 42.00, 8200, 104),
    ('t_camp_feb', 'tiktok', 'TikTok App Ads - Feb 2023 - Interest Gaming',
     '2023-02-06', '2023-02-28', 42.00, 8000, 100);

-- ============================================================
-- PART 2 - dim_users (120 users)
-- ============================================================
INSERT INTO dim_users (user_id, install_date, channel, campaign_id, platform)
SELECT
    'u_or_' || LPAD(n::TEXT, 3, '0') AS user_id,
    CASE WHEN n <= 15 THEN DATE '2023-01-02' ELSE DATE '2023-02-06' END,
    'organic',
    NULL::VARCHAR(30),
    CASE WHEN n <= 18 THEN 'iOS' ELSE 'Android' END
FROM generate_series(1, 30) AS gs(n);

INSERT INTO dim_users (user_id, install_date, channel, campaign_id, platform)
SELECT
    'u_go_' || LPAD(n::TEXT, 3, '0') AS user_id,
    CASE WHEN n <= 15 THEN DATE '2023-01-02' ELSE DATE '2023-02-06' END,
    'google',
    CASE WHEN n <= 15 THEN 'g_camp_jan' ELSE 'g_camp_feb' END,
    CASE WHEN n <= 18 THEN 'iOS' ELSE 'Android' END
FROM generate_series(1, 30) AS gs(n);

INSERT INTO dim_users (user_id, install_date, channel, campaign_id, platform)
SELECT
    'u_me_' || LPAD(n::TEXT, 3, '0') AS user_id,
    CASE WHEN n <= 15 THEN DATE '2023-01-02' ELSE DATE '2023-02-06' END,
    'meta',
    CASE WHEN n <= 15 THEN 'm_camp_jan' ELSE 'm_camp_feb' END,
    CASE WHEN n <= 18 THEN 'iOS' ELSE 'Android' END
FROM generate_series(1, 30) AS gs(n);

INSERT INTO dim_users (user_id, install_date, channel, campaign_id, platform)
SELECT
    'u_tk_' || LPAD(n::TEXT, 3, '0') AS user_id,
    CASE WHEN n <= 15 THEN DATE '2023-01-02' ELSE DATE '2023-02-06' END,
    'tiktok',
    CASE WHEN n <= 15 THEN 't_camp_jan' ELSE 't_camp_feb' END,
    CASE WHEN n <= 18 THEN 'iOS' ELSE 'Android' END
FROM generate_series(1, 30) AS gs(n);

-- ============================================================
-- PART 3 - fct_revenue
-- ============================================================
WITH payer_tiers (user_id, revenue_tier) AS (
    VALUES
        -- Organic: 5 power users, 10 active payers
        ('u_or_001', 'organic_power'),
        ('u_or_002', 'organic_power'),
        ('u_or_003', 'organic_power'),
        ('u_or_016', 'organic_power'),
        ('u_or_017', 'organic_power'),
        ('u_or_004', 'organic_active'),
        ('u_or_005', 'organic_active'),
        ('u_or_006', 'organic_active'),
        ('u_or_007', 'organic_active'),
        ('u_or_008', 'organic_active'),
        ('u_or_009', 'organic_active'),
        ('u_or_010', 'organic_active'),
        ('u_or_018', 'organic_active'),
        ('u_or_019', 'organic_active'),
        ('u_or_020', 'organic_active'),

        -- Google: profitable paid channel with late D60/D90 revenue
        ('u_go_001', 'google_power'),
        ('u_go_002', 'google_power'),
        ('u_go_016', 'google_power'),
        ('u_go_003', 'google_active'),
        ('u_go_004', 'google_active'),
        ('u_go_005', 'google_active'),
        ('u_go_006', 'google_active'),
        ('u_go_007', 'google_active'),
        ('u_go_008', 'google_active'),
        ('u_go_017', 'google_active'),
        ('u_go_018', 'google_active'),
        ('u_go_019', 'google_active'),
        ('u_go_020', 'google_active'),

        -- Meta: one strong payer, one lighter repeat payer, and active users
        ('u_me_001', 'meta_top_power'),
        ('u_me_016', 'meta_power'),
        ('u_me_002', 'meta_active'),
        ('u_me_003', 'meta_active'),
        ('u_me_004', 'meta_active'),
        ('u_me_005', 'meta_active'),
        ('u_me_017', 'meta_active'),
        ('u_me_018', 'meta_active'),
        ('u_me_019', 'meta_active'),
        ('u_me_020', 'meta_active'),

        -- TikTok: low purchase depth; revenue stops after D30
        ('u_tk_001', 'tiktok_power'),
        ('u_tk_016', 'tiktok_power'),
        ('u_tk_002', 'tiktok_active'),
        ('u_tk_003', 'tiktok_active'),
        ('u_tk_004', 'tiktok_active'),
        ('u_tk_017', 'tiktok_active'),
        ('u_tk_018', 'tiktok_active')
),
tier_schedule (revenue_tier, days_since_install, revenue_amount) AS (
    VALUES
        ('organic_power', 0, 2.99),
        ('organic_power', 7, 4.99),
        ('organic_power', 14, 4.99),
        ('organic_power', 30, 9.99),
        ('organic_power', 60, 4.99),
        ('organic_power', 90, 4.99),
        ('organic_active', 7, 2.99),

        ('google_power', 0, 2.99),
        ('google_power', 7, 4.99),
        ('google_power', 30, 9.99),
        ('google_power', 60, 4.99),
        ('google_power', 90, 4.99),
        ('google_active', 7, 2.99),

        ('meta_top_power', 0, 2.99),
        ('meta_top_power', 7, 4.99),
        ('meta_top_power', 30, 9.99),
        ('meta_top_power', 60, 4.99),
        ('meta_top_power', 90, 9.99),
        ('meta_power', 0, 2.99),
        ('meta_power', 7, 4.99),
        ('meta_power', 30, 9.99),
        ('meta_active', 7, 2.99),

        ('tiktok_power', 7, 2.99),
        ('tiktok_power', 30, 4.99),
        ('tiktok_active', 7, 0.99)
)
INSERT INTO fct_revenue
    (user_id, revenue_date, revenue_amount, days_since_install)
SELECT
    pt.user_id,
    u.install_date + ts.days_since_install,
    ts.revenue_amount,
    ts.days_since_install
FROM payer_tiers pt
JOIN tier_schedule ts
    ON ts.revenue_tier = pt.revenue_tier
JOIN dim_users u
    ON u.user_id = pt.user_id;

-- ============================================================
-- PART 4 - fct_funnel_events
-- ============================================================

-- Step 1 and 2: every installed user starts the tutorial.
INSERT INTO fct_funnel_events (user_id, event_date, funnel_step, step_order)
SELECT user_id, install_date, 'install', 1 FROM dim_users
UNION ALL
SELECT user_id, install_date, 'tutorial_start', 2 FROM dim_users;

-- Step 3: tutorial completion by channel.
WITH tutorial_completers (user_id) AS (
    SELECT 'u_or_' || LPAD(n::TEXT, 3, '0') FROM generate_series(1, 24) AS gs(n)
    UNION ALL
    SELECT 'u_go_' || LPAD(n::TEXT, 3, '0') FROM generate_series(1, 15) AS gs(n)
    UNION ALL
    SELECT 'u_go_' || LPAD(n::TEXT, 3, '0') FROM generate_series(16, 20) AS gs(n)
    UNION ALL
    SELECT 'u_me_' || LPAD(n::TEXT, 3, '0') FROM generate_series(1, 12) AS gs(n)
    UNION ALL
    SELECT 'u_me_' || LPAD(n::TEXT, 3, '0') FROM generate_series(16, 20) AS gs(n)
    UNION ALL
    SELECT 'u_tk_' || LPAD(n::TEXT, 3, '0') FROM generate_series(1, 9) AS gs(n)
    UNION ALL
    SELECT 'u_tk_' || LPAD(n::TEXT, 3, '0') FROM generate_series(16, 18) AS gs(n)
)
INSERT INTO fct_funnel_events (user_id, event_date, funnel_step, step_order)
SELECT u.user_id, u.install_date, 'tutorial_complete', 3
FROM tutorial_completers tc
JOIN dim_users u
    ON u.user_id = tc.user_id;

-- Step 4: first-session completion. Payers are a subset of these users.
WITH session_completers (user_id) AS (
    SELECT 'u_or_' || LPAD(n::TEXT, 3, '0') FROM generate_series(1, 15) AS gs(n)
    UNION ALL
    SELECT 'u_or_' || LPAD(n::TEXT, 3, '0') FROM generate_series(16, 20) AS gs(n)
    UNION ALL
    SELECT 'u_go_' || LPAD(n::TEXT, 3, '0') FROM generate_series(1, 13) AS gs(n)
    UNION ALL
    SELECT 'u_go_' || LPAD(n::TEXT, 3, '0') FROM generate_series(16, 20) AS gs(n)
    UNION ALL
    SELECT 'u_me_' || LPAD(n::TEXT, 3, '0') FROM generate_series(1, 9) AS gs(n)
    UNION ALL
    SELECT 'u_me_' || LPAD(n::TEXT, 3, '0') FROM generate_series(16, 20) AS gs(n)
    UNION ALL
    SELECT 'u_tk_' || LPAD(n::TEXT, 3, '0') FROM generate_series(1, 5) AS gs(n)
    UNION ALL
    SELECT 'u_tk_' || LPAD(n::TEXT, 3, '0') FROM generate_series(16, 18) AS gs(n)
)
INSERT INTO fct_funnel_events (user_id, event_date, funnel_step, step_order)
SELECT u.user_id, u.install_date, 'first_session_end', 4
FROM session_completers sc
JOIN dim_users u
    ON u.user_id = sc.user_id;

-- Step 5: first purchase from the user's first revenue event.
INSERT INTO fct_funnel_events (user_id, event_date, funnel_step, step_order)
SELECT
    u.user_id,
    u.install_date + MIN(r.days_since_install),
    'first_purchase',
    5
FROM dim_users u
JOIN fct_revenue r
    ON r.user_id = u.user_id
GROUP BY u.user_id, u.install_date;

-- Step 6: second purchase from the user's second revenue event.
WITH ordered_revenue AS (
    SELECT
        r.user_id,
        r.days_since_install,
        ROW_NUMBER() OVER (
            PARTITION BY r.user_id
            ORDER BY r.days_since_install, r.revenue_id
        ) AS purchase_number
    FROM fct_revenue r
)
INSERT INTO fct_funnel_events (user_id, event_date, funnel_step, step_order)
SELECT
    u.user_id,
    u.install_date + o.days_since_install,
    'second_purchase',
    6
FROM ordered_revenue o
JOIN dim_users u
    ON u.user_id = o.user_id
WHERE o.purchase_number = 2;
