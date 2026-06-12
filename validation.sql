-- ============================================================
-- Project:   sql-ltv-roas-funnel
-- Purpose:   Reproducibility and data-quality checks
-- Dialect:   PostgreSQL 15
-- ============================================================

WITH expected_user_counts (channel, expected_users) AS (
    VALUES
        ('google', 30),
        ('meta', 30),
        ('organic', 30),
        ('tiktok', 30)
),

actual_user_counts AS (
    SELECT
        channel,
        COUNT(*) AS users
    FROM dim_users
    GROUP BY channel
),

expected_campaign_installs (campaign_id, expected_installs) AS (
    VALUES
        ('g_camp_jan', 15),
        ('g_camp_feb', 15),
        ('m_camp_jan', 15),
        ('m_camp_feb', 15),
        ('t_camp_jan', 15),
        ('t_camp_feb', 15)
),

actual_campaign_installs AS (
    SELECT
        c.campaign_id,
        COUNT(u.user_id) AS installs
    FROM dim_campaigns c
    LEFT JOIN dim_users u
        ON u.campaign_id = c.campaign_id
    GROUP BY c.campaign_id
),

expected_spend (channel, expected_spend) AS (
    VALUES
        ('google', 105.00::NUMERIC),
        ('meta', 126.00::NUMERIC),
        ('tiktok', 84.00::NUMERIC)
),

actual_spend AS (
    SELECT
        channel,
        SUM(total_spend) AS total_spend
    FROM dim_campaigns
    GROUP BY channel
),

expected_revenue (channel, expected_revenue_d90, expected_arpu_d90) AS (
    VALUES
        ('organic', 194.60::NUMERIC, 6.4867::NUMERIC),
        ('google', 113.75::NUMERIC, 3.7917::NUMERIC),
        ('meta', 74.84::NUMERIC, 2.4947::NUMERIC),
        ('tiktok', 20.91::NUMERIC, 0.6970::NUMERIC)
),

actual_revenue AS (
    SELECT
        u.channel,
        COUNT(DISTINCT u.user_id) AS installs,
        COALESCE(SUM(r.revenue_amount), 0) AS revenue_d90,
        COALESCE(SUM(r.revenue_amount), 0)
            / NULLIF(COUNT(DISTINCT u.user_id), 0) AS arpu_d90
    FROM dim_users u
    LEFT JOIN fct_revenue r
        ON r.user_id = u.user_id
       AND r.days_since_install BETWEEN 0 AND 90
    GROUP BY u.channel
),

expected_funnel_counts (step_order, funnel_step, expected_users) AS (
    VALUES
        (1, 'install', 120),
        (2, 'tutorial_start', 120),
        (3, 'tutorial_complete', 73),
        (4, 'first_session_end', 60),
        (5, 'first_purchase', 45),
        (6, 'second_purchase', 12)
),

actual_funnel_counts AS (
    SELECT
        step_order,
        funnel_step,
        COUNT(DISTINCT user_id) AS users_at_step
    FROM fct_funnel_events
    GROUP BY step_order, funnel_step
),

funnel_monotonic AS (
    SELECT
        step_order,
        funnel_step,
        users_at_step,
        LAG(users_at_step) OVER (ORDER BY step_order) AS prior_step_users
    FROM actual_funnel_counts
),

first_purchase_subset AS (
    SELECT
        COUNT(*) AS failing_users
    FROM fct_funnel_events fp
    LEFT JOIN fct_funnel_events fs
        ON fs.user_id = fp.user_id
       AND fs.funnel_step = 'first_session_end'
    WHERE fp.funnel_step = 'first_purchase'
      AND fs.user_id IS NULL
),

view_row_count AS (
    SELECT COUNT(*) AS view_rows
    FROM v_user_campaign
),

view_duplicate_users AS (
    SELECT COUNT(*) AS duplicated_user_ids
    FROM (
        SELECT user_id
        FROM v_user_campaign
        GROUP BY user_id
        HAVING COUNT(*) > 1
    ) d
),

channel_mismatch AS (
    SELECT COUNT(*) AS mismatched_rows
    FROM dim_users u
    JOIN dim_campaigns c
        ON c.campaign_id = u.campaign_id
    WHERE u.channel <> c.channel
),

validation_results AS (
    SELECT
        'dim_users_total' AS check_name,
        'all' AS dimension,
        COUNT(*)::TEXT AS actual_value,
        '120' AS expected_value,
        CASE WHEN COUNT(*) = 120 THEN 'PASS' ELSE 'FAIL' END AS status
    FROM dim_users

    UNION ALL

    SELECT
        'dim_campaigns_total',
        'all',
        COUNT(*)::TEXT,
        '6',
        CASE WHEN COUNT(*) = 6 THEN 'PASS' ELSE 'FAIL' END
    FROM dim_campaigns

    UNION ALL

    SELECT
        'users_by_channel',
        e.channel,
        COALESCE(a.users, 0)::TEXT,
        e.expected_users::TEXT,
        CASE WHEN COALESCE(a.users, 0) = e.expected_users THEN 'PASS' ELSE 'FAIL' END
    FROM expected_user_counts e
    LEFT JOIN actual_user_counts a
        ON a.channel = e.channel

    UNION ALL

    SELECT
        'installs_by_campaign',
        e.campaign_id,
        COALESCE(a.installs, 0)::TEXT,
        e.expected_installs::TEXT,
        CASE WHEN COALESCE(a.installs, 0) = e.expected_installs THEN 'PASS' ELSE 'FAIL' END
    FROM expected_campaign_installs e
    LEFT JOIN actual_campaign_installs a
        ON a.campaign_id = e.campaign_id

    UNION ALL

    SELECT
        'spend_by_channel',
        e.channel,
        ROUND(COALESCE(a.total_spend, 0), 2)::TEXT,
        ROUND(e.expected_spend, 2)::TEXT,
        CASE
            WHEN ROUND(COALESCE(a.total_spend, 0), 2) = ROUND(e.expected_spend, 2)
                THEN 'PASS'
            ELSE 'FAIL'
        END
    FROM expected_spend e
    LEFT JOIN actual_spend a
        ON a.channel = e.channel

    UNION ALL

    SELECT
        'revenue_d90_by_channel',
        e.channel,
        ROUND(COALESCE(a.revenue_d90, 0), 2)::TEXT,
        ROUND(e.expected_revenue_d90, 2)::TEXT,
        CASE
            WHEN ROUND(COALESCE(a.revenue_d90, 0), 2) = ROUND(e.expected_revenue_d90, 2)
                THEN 'PASS'
            ELSE 'FAIL'
        END
    FROM expected_revenue e
    LEFT JOIN actual_revenue a
        ON a.channel = e.channel

    UNION ALL

    SELECT
        'arpu_d90_by_channel',
        e.channel,
        ROUND(COALESCE(a.arpu_d90, 0), 4)::TEXT,
        ROUND(e.expected_arpu_d90, 4)::TEXT,
        CASE
            WHEN ROUND(COALESCE(a.arpu_d90, 0), 4) = ROUND(e.expected_arpu_d90, 4)
                THEN 'PASS'
            ELSE 'FAIL'
        END
    FROM expected_revenue e
    LEFT JOIN actual_revenue a
        ON a.channel = e.channel

    UNION ALL

    SELECT
        'funnel_count_by_step',
        e.funnel_step,
        COALESCE(a.users_at_step, 0)::TEXT,
        e.expected_users::TEXT,
        CASE WHEN COALESCE(a.users_at_step, 0) = e.expected_users THEN 'PASS' ELSE 'FAIL' END
    FROM expected_funnel_counts e
    LEFT JOIN actual_funnel_counts a
        ON a.step_order = e.step_order
       AND a.funnel_step = e.funnel_step

    UNION ALL

    SELECT
        'funnel_monotonicity',
        funnel_step,
        users_at_step::TEXT,
        COALESCE(prior_step_users::TEXT, 'first step'),
        CASE
            WHEN prior_step_users IS NULL THEN 'PASS'
            WHEN users_at_step <= prior_step_users THEN 'PASS'
            ELSE 'FAIL'
        END
    FROM funnel_monotonic

    UNION ALL

    SELECT
        'first_purchase_subset_of_first_session',
        'all',
        failing_users::TEXT,
        '0',
        CASE WHEN failing_users = 0 THEN 'PASS' ELSE 'FAIL' END
    FROM first_purchase_subset

    UNION ALL

    SELECT
        'v_user_campaign_row_count',
        'all',
        view_rows::TEXT,
        (SELECT COUNT(*)::TEXT FROM dim_users),
        CASE WHEN view_rows = (SELECT COUNT(*) FROM dim_users) THEN 'PASS' ELSE 'FAIL' END
    FROM view_row_count

    UNION ALL

    SELECT
        'v_user_campaign_duplicate_users',
        'all',
        duplicated_user_ids::TEXT,
        '0',
        CASE WHEN duplicated_user_ids = 0 THEN 'PASS' ELSE 'FAIL' END
    FROM view_duplicate_users

    UNION ALL

    SELECT
        'campaign_user_channel_mismatch',
        'all',
        mismatched_rows::TEXT,
        '0',
        CASE WHEN mismatched_rows = 0 THEN 'PASS' ELSE 'FAIL' END
    FROM channel_mismatch
)

SELECT
    check_name,
    dimension,
    actual_value,
    expected_value,
    status
FROM validation_results
ORDER BY
    CASE WHEN status = 'FAIL' THEN 0 ELSE 1 END,
    check_name,
    dimension;
