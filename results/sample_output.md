# Sample Output - sql-ltv-roas-funnel

Annotated output from the corrected PostgreSQL analysis.

Dataset: 120 users, 4 channels, 6 paid campaigns, D0-D90 revenue window.

## Validation Highlights

```text
check_name                         dimension  actual_value  expected_value  status
---------------------------------  ---------  ------------  --------------  ------
dim_users_total                    all        120           120             PASS
dim_campaigns_total                all        6             6               PASS
v_user_campaign_row_count          all        120           120             PASS
v_user_campaign_duplicate_users    all        0             0               PASS
campaign_user_channel_mismatch     all        0             0               PASS
```

## Query 01 - LTV Curves

### Part A - ARPU at Standard Milestones

```text
channel  | cohort_size | arpu_d7 | arpu_d14 | arpu_d30 | arpu_d60 | arpu_d90 | payers_d30 | payer_rate_d30_pct | arppu_d30
---------+-------------+---------+----------+----------+----------+----------+------------+--------------------+-----------
organic  | 30          | 2.3267  | 3.1583   | 4.8233   | 5.6550   | 6.4867   | 15         | 50.0               | 9.65
google   | 30          | 1.7947  | 1.7947   | 2.7937   | 3.2927   | 3.7917   | 13         | 43.3               | 6.45
meta     | 30          | 1.3293  | 1.3293   | 1.9953   | 2.1617   | 2.4947   | 10         | 33.3               | 5.99
tiktok   | 30          | 0.3643  | 0.3643   | 0.6970   | 0.6970   | 0.6970   | 7          | 23.3               | 2.99
```

Interpretation:

- Organic is the quality benchmark at $6.49 D90 ARPU.
- Google continues growing after D30 and is the only paid channel above breakeven by D90.
- Meta has some long-tail revenue but remains below CPI by D90.
- TikTok revenue is flat after D30.

### Part C - LTV by Cohort

```text
channel  | install_month | cohort_size | arpu_d30 | arpu_d90 | d30_as_pct_of_d90
---------+---------------+-------------+----------+----------+-------------------
google   | 2023-01-01    | 15          | 3.5920   | 4.9227   | 73.0
google   | 2023-02-01    | 15          | 1.9953   | 2.6607   | 75.0
meta     | 2023-01-01    | 15          | 1.9953   | 2.9940   | 66.6
meta     | 2023-02-01    | 15          | 1.9953   | 1.9953   | 100.0
organic  | 2023-01-01    | 15          | 5.9873   | 7.9833   | 75.0
organic  | 2023-02-01    | 15          | 3.6593   | 4.9900   | 73.3
tiktok   | 2023-01-01    | 15          | 0.7300   | 0.7300   | 100.0
tiktok   | 2023-02-01    | 15          | 0.6640   | 0.6640   | 100.0
```

## Query 02 - ROAS by Campaign

### Part A - Campaign-Level ROAS

```text
campaign_id | channel | spend  | installs | cpi  | revenue_d30 | revenue_d90 | roas_d90_pct | campaign_status
------------+---------+--------+----------+------+-------------+-------------+--------------+----------------
g_camp_jan  | google  | 52.50  | 15       | 3.50 | 53.88       | 73.84       | 140.6        | PROFITABLE
g_camp_feb  | google  | 52.50  | 15       | 3.50 | 29.93       | 39.91       | 76.0         | NEAR_BREAKEVEN
m_camp_jan  | meta    | 63.00  | 15       | 4.20 | 29.93       | 44.91       | 71.3         | NEAR_BREAKEVEN
m_camp_feb  | meta    | 63.00  | 15       | 4.20 | 29.93       | 29.93       | 47.5         | UNDERPERFORMING
t_camp_jan  | tiktok  | 42.00  | 15       | 2.80 | 10.95       | 10.95       | 26.1         | UNDERPERFORMING
t_camp_feb  | tiktok  | 42.00  | 15       | 2.80 | 9.96        | 9.96        | 23.7         | UNDERPERFORMING
```

### Part B - Channel-Level ROAS

```text
channel  | installs | total_spend | total_revenue_d90 | blended_cpi | arpu_d90 | roas_d90_pct | ltv_cac_ratio_d90
---------+----------+-------------+-------------------+-------------+----------+--------------+------------------
organic  | 30       | 0.00        | 194.60            | 0.00        | 6.4867   | NULL         | NULL
google   | 30       | 105.00      | 113.75            | 3.50        | 3.7917   | 108.3        | 1.08
meta     | 30       | 126.00      | 74.84             | 4.20        | 2.4947   | 59.4         | 0.59
tiktok   | 30       | 84.00       | 20.91             | 2.80        | 0.6970   | 24.9         | 0.25
```

Decision framing:

- Google is profitable by D90 and is the best paid channel.
- Meta is below breakeven and needs either longer-window evidence or a tighter audience.
- TikTok is low quality despite lower CPI.

## Query 03 - Funnel Analysis

### Part A - Overall Funnel Conversion

```text
step_order | funnel_step        | users_at_step | pct_of_installs | step_conversion_pct | users_dropped
-----------+--------------------+---------------+-----------------+---------------------+--------------
1          | install            | 120           | 100.0           | NULL                | NULL
2          | tutorial_start     | 120           | 100.0           | 100.0               | 0
3          | tutorial_complete  | 73            | 60.8            | 60.8                | 47
4          | first_session_end  | 60            | 50.0            | 82.2                | 13
5          | first_purchase     | 45            | 37.5            | 75.0                | 15
6          | second_purchase    | 12            | 10.0            | 26.7                | 33
```

Largest drop: tutorial_start to tutorial_complete. This points to onboarding quality as a major driver of monetization potential.

### Part C - Funnel Pivot by Channel

```text
channel  | installs | tutorial_complete_pct | first_session_end_pct | first_purchase_pct | second_purchase_pct | repeat_buyer_pct
---------+----------+-----------------------+-----------------------+--------------------+---------------------+-----------------
organic  | 30       | 80.0                  | 66.7                  | 50.0               | 16.7                | 33.3
google   | 30       | 66.7                  | 60.0                  | 43.3               | 10.0                | 23.1
meta     | 30       | 56.7                  | 46.7                  | 33.3               | 6.7                 | 20.0
tiktok   | 30       | 40.0                  | 26.7                  | 23.3               | 6.7                 | 28.6
```

### Part D - Upper-Funnel Campaign Metrics

```text
campaign_id | channel | impressions | clicks | installs | ctr_pct | click_to_install_cvr_pct | installs_per_1000_impressions | cpi
------------+---------+-------------+--------+----------+---------+--------------------------+-------------------------------+-----
m_camp_feb  | meta    | 5100        | 80     | 15       | 1.57    | 18.75                    | 2.94                          | 4.20
m_camp_jan  | meta    | 5200        | 84     | 15       | 1.62    | 17.86                    | 2.88                          | 4.20
g_camp_jan  | google  | 3500        | 90     | 15       | 2.57    | 16.67                    | 4.29                          | 3.50
g_camp_feb  | google  | 3600        | 92     | 15       | 2.56    | 16.30                    | 4.17                          | 3.50
t_camp_feb  | tiktok  | 8000        | 100    | 15       | 1.25    | 15.00                    | 1.88                          | 2.80
t_camp_jan  | tiktok  | 8200        | 104    | 15       | 1.27    | 14.42                    | 1.83                          | 2.80
```

## Query 04 - Payback Period

### Part B - First Observed Payback Day

```text
channel | observed_payback_day | arpu_at_payback | cpi  | roas_pct_at_payback
--------+----------------------+-----------------+------+--------------------
google  | 90                   | 3.7917          | 3.50 | 108.3
meta    | NULL                 | 2.4947          | 4.20 | 59.4
tiktok  | NULL                 | 0.6970          | 2.80 | 24.9
```

### Part C - Interpolated / Projected Payback

```text
channel | arpu_d30 | arpu_d60 | arpu_d90 | cpi  | daily_arpu_rate_d60_d90 | estimated_payback_day
--------+----------+----------+----------+------+-------------------------+----------------------
google  | 2.7937   | 3.2927   | 3.7917   | 3.50 | 0.016633                | ~D72.5 interpolated
meta    | 1.9953   | 2.1617   | 2.4947   | 4.20 | 0.011100                | ~D244 projected
tiktok  | 0.6970   | 0.6970   | 0.6970   | 2.80 | 0.000000                | NEVER under D60-D90 run rate
```

## Query 05 - Revenue Cohort Matrix

### Part C - Revenue Concentration

```text
user_segment | user_count | segment_revenue | pct_of_total_revenue | avg_ltv_per_user | max_ltv
-------------+------------+-----------------+----------------------+------------------+--------
Top 10%      | 12         | 315.43          | 78.1                 | 26.2858          | 32.95
Bottom 90%   | 108        | 88.67           | 21.9                 | 0.8210           | 2.99
```

Interpretation: revenue is highly concentrated, so UA quality should be judged on high-LTV user acquisition, not install volume alone.

## Query 06 - Channel ROI Summary

### Part A - Full Channel Scorecard

```text
channel  | installs | cpi  | arpu_d90 | roas_d90_pct | ltv_cac_d90 | tutorial_cvr_pct | purchase_cvr_pct | roi_score | budget_action
---------+----------+------+----------+--------------+-------------+------------------+------------------+-----------+-----------------------------------------
organic  | 30       | 0.00 | 6.4867   | organic      | organic     | 80.0             | 50.0             | 100.0     | Maximize learnings for lookalike audiences
google   | 30       | 3.50 | 3.7917   | 108.3%       | 1.08        | 66.7             | 43.3             | 66.7      | Scale budget
meta     | 30       | 4.20 | 2.4947   | 59.4%        | 0.59        | 56.7             | 33.3             | 33.3      | Reduce budget and fix creative/audience
tiktok   | 30       | 2.80 | 0.6970   | 24.9%        | 0.25        | 40.0             | 23.3             | 0.0       | Exit or relaunch with new creative
```

### Part B - Budget Reallocation Simulation

```text
channel | cpi  | arpu_d90 | current_spend | current_installs | new_spend | new_installs | install_delta | projected_revenue_delta_d90 | reallocation_roas
--------+------+----------+---------------+------------------+-----------+--------------+---------------+-----------------------------+------------------
google  | 3.50 | 3.7917   | 105.00        | 30.0             | 135.00    | 38.6         | 8.6           | 32.50                       | 1.08
meta    | 4.20 | 2.4947   | 126.00        | 30.0             | 126.00    | 30.0         | 0.0           | 0.00                        | NULL
tiktok  | 2.80 | 0.6970   | 84.00         | 30.0             | 54.00     | 19.3         | -10.7         | -7.47                       | 0.25
```

Net modeled impact of the $30 shift from TikTok to Google: +$25.03 D90 revenue.

## Final Recommendation

Scale Google cautiously because it is the only paid channel above D90 breakeven. Reduce Meta until longer-window revenue or targeting improvements justify spend. Exit or relaunch TikTok because its low CPI does not compensate for poor payer quality and flat post-D30 revenue. Use organic users as the benchmark audience for lookalike modeling and high-LTV acquisition research.
