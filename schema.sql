-- ============================================================
-- Project:   sql-ltv-roas-funnel
-- Purpose:   LTV measurement, ROAS attribution, and funnel analysis
-- Scenario:  Synthetic mobile gaming user acquisition case study
--            120 users, 6 paid UA campaigns, 4 channels
--            Revenue tracked from D0 through D90 per user
-- Dialect:   PostgreSQL 15
-- Created:   2026-05-22
-- ============================================================

DROP VIEW IF EXISTS v_user_campaign;
DROP TABLE IF EXISTS fct_funnel_events CASCADE;
DROP TABLE IF EXISTS fct_revenue       CASCADE;
DROP TABLE IF EXISTS dim_users         CASCADE;
DROP TABLE IF EXISTS dim_campaigns     CASCADE;

-- ------------------------------------------------------------
-- 1. dim_campaigns - one row per paid UA campaign.
--    Organic users have no campaign_id in dim_users.
-- ------------------------------------------------------------
CREATE TABLE dim_campaigns (
    campaign_id    VARCHAR(30)  PRIMARY KEY,
    channel        VARCHAR(20)  NOT NULL
        CHECK (channel IN ('google', 'meta', 'tiktok')),
    campaign_name  VARCHAR(100) NOT NULL,
    start_date     DATE         NOT NULL,
    end_date       DATE,
    total_spend    NUMERIC(10,2) NOT NULL CHECK (total_spend >= 0),
    impressions    INT           NOT NULL CHECK (impressions >= 0),
    clicks         INT           NOT NULL CHECK (clicks >= 0),
    CHECK (end_date IS NULL OR end_date >= start_date),
    CHECK (clicks <= impressions)
);

-- ------------------------------------------------------------
-- 2. dim_users - one row per installed user.
--    campaign_id NULL means organic attribution.
-- ------------------------------------------------------------
CREATE TABLE dim_users (
    user_id        VARCHAR(20)  PRIMARY KEY,
    install_date   DATE         NOT NULL,
    channel        VARCHAR(20)  NOT NULL
        CHECK (channel IN ('organic', 'google', 'meta', 'tiktok')),
    campaign_id    VARCHAR(30)  REFERENCES dim_campaigns(campaign_id),
    platform       VARCHAR(20)  NOT NULL
        CHECK (platform IN ('iOS', 'Android')),
    country        VARCHAR(5)   NOT NULL DEFAULT 'US',
    CHECK (
        (channel = 'organic' AND campaign_id IS NULL)
        OR
        (channel <> 'organic' AND campaign_id IS NOT NULL)
    )
);

CREATE INDEX idx_users_channel    ON dim_users (channel);
CREATE INDEX idx_users_install    ON dim_users (install_date);
CREATE INDEX idx_users_campaign   ON dim_users (campaign_id);

-- ------------------------------------------------------------
-- 3. fct_revenue - one row per monetization event.
-- ------------------------------------------------------------
CREATE TABLE fct_revenue (
    revenue_id     BIGINT        GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    user_id        VARCHAR(20)   NOT NULL REFERENCES dim_users(user_id),
    revenue_date   DATE          NOT NULL,
    revenue_amount NUMERIC(10,2) NOT NULL CHECK (revenue_amount > 0),
    revenue_type   VARCHAR(30)   NOT NULL DEFAULT 'iap'
        CHECK (revenue_type IN ('iap', 'ad_revenue')),
    days_since_install INT       NOT NULL CHECK (days_since_install >= 0)
);

CREATE INDEX idx_revenue_user        ON fct_revenue (user_id);
CREATE INDEX idx_revenue_date        ON fct_revenue (revenue_date);
CREATE INDEX idx_revenue_dsi         ON fct_revenue (days_since_install);

-- ------------------------------------------------------------
-- 4. fct_funnel_events - one row per user per completed funnel step.
-- ------------------------------------------------------------
CREATE TABLE fct_funnel_events (
    event_id       BIGINT       GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    user_id        VARCHAR(20)  NOT NULL REFERENCES dim_users(user_id),
    event_date     DATE         NOT NULL,
    funnel_step    VARCHAR(50)  NOT NULL,
    step_order     INT          NOT NULL,
    UNIQUE (user_id, funnel_step),
    CHECK (
        (funnel_step = 'install'             AND step_order = 1) OR
        (funnel_step = 'tutorial_start'      AND step_order = 2) OR
        (funnel_step = 'tutorial_complete'   AND step_order = 3) OR
        (funnel_step = 'first_session_end'   AND step_order = 4) OR
        (funnel_step = 'first_purchase'      AND step_order = 5) OR
        (funnel_step = 'second_purchase'     AND step_order = 6)
    )
);

CREATE INDEX idx_funnel_user    ON fct_funnel_events (user_id);
CREATE INDEX idx_funnel_step    ON fct_funnel_events (funnel_step);

-- ------------------------------------------------------------
-- 5. Analytical view - one row per user with campaign context.
--    CPI is calculated from campaign spend divided by campaign installs.
-- ------------------------------------------------------------
CREATE OR REPLACE VIEW v_user_campaign AS
WITH campaign_installs AS (
    SELECT
        campaign_id,
        COUNT(*) AS installs
    FROM dim_users
    WHERE campaign_id IS NOT NULL
    GROUP BY campaign_id
)
SELECT
    u.user_id,
    u.install_date,
    u.channel,
    u.campaign_id,
    u.platform,
    u.country,
    c.campaign_name,
    c.total_spend,
    c.impressions,
    c.clicks,
    ci.installs AS campaign_installs,
    ROUND(c.total_spend / NULLIF(ci.installs, 0), 4) AS cpi
FROM dim_users u
LEFT JOIN dim_campaigns c
    ON c.campaign_id = u.campaign_id
LEFT JOIN campaign_installs ci
    ON ci.campaign_id = u.campaign_id;

-- ------------------------------------------------------------
-- Quick validation examples are consolidated in validation.sql.
-- ------------------------------------------------------------
