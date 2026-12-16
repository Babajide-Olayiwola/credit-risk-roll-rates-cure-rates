WITH monthly_snapshots AS (
    -- Step 1: Deduplicate daily DPD logs down to the latest snapshot per loan per month
    SELECT DISTINCT ON (dh.loan_id, date_trunc('month', dh.observation_date))
        dh.loan_id,
        dh.observation_date,
        date_trunc('month', dh.observation_date)::date AS obs_month,
        dh.dpd,
        dh.outstanding_principal,
        CASE 
            WHEN dh.dpd = 0 THEN '0. Current (0 DPD)'
            WHEN dh.dpd BETWEEN 1 AND 30 THEN '1. 1-30 DPD'
            WHEN dh.dpd BETWEEN 31 AND 60 THEN '2. 31-60 DPD'
            WHEN dh.dpd BETWEEN 61 AND 90 THEN '3. 61-90 DPD'
            WHEN dh.dpd BETWEEN 91 AND 180 THEN '4. 91-180 DPD'
            ELSE '5. 181+ DPD'
        END AS dpd_bucket,
        CASE 
            WHEN dh.dpd = 0 THEN 0
            WHEN dh.dpd BETWEEN 1 AND 30 THEN 1
            WHEN dh.dpd BETWEEN 31 AND 60 THEN 2
            WHEN dh.dpd BETWEEN 61 AND 90 THEN 3
            WHEN dh.dpd BETWEEN 91 AND 180 THEN 4
            ELSE 5
        END AS bucket_rank
    FROM credit.dpd_history dh
    WHERE dh.observation_date >= '2026-07-01'::date
    ORDER BY dh.loan_id, date_trunc('month', dh.observation_date), dh.observation_date DESC
),

monthly_transitions AS (
    -- Step 2: Pair each loan's current month (Aug 2026) with its previous month (Jul 2026)
    SELECT
        loan_id,
        obs_month AS current_month,
        LAG(obs_month) OVER (PARTITION BY loan_id ORDER BY obs_month) AS prev_month,
        LAG(dpd_bucket) OVER (PARTITION BY loan_id ORDER BY obs_month) AS prev_bucket,
        dpd_bucket AS current_bucket,
        LAG(bucket_rank) OVER (PARTITION BY loan_id ORDER BY obs_month) AS prev_rank,
        bucket_rank AS current_rank,
        LAG(outstanding_principal) OVER (PARTITION BY loan_id ORDER BY obs_month) AS prev_principal,
        outstanding_principal AS current_principal
    FROM monthly_snapshots
),

valid_consecutive_transitions AS (
    -- Step 3: Keep consecutive month-to-month transitions (July 2026 -> August 2026)
    SELECT
        prev_bucket,
        current_bucket,
        prev_rank,
        current_rank,
        CASE
            WHEN current_rank > prev_rank THEN 'Roll Forward (Worsened)'
            WHEN current_rank = 0 AND prev_rank > 0 THEN 'Full Cure (Back to Current)'
            WHEN current_rank < prev_rank THEN 'Partial Improvement'
            ELSE 'Stayed in Same Bucket'
        END AS movement_type,
        loan_id,
        prev_principal
    FROM monthly_transitions
    WHERE prev_month IS NOT NULL
      AND (
          (EXTRACT(YEAR FROM current_month) - EXTRACT(YEAR FROM prev_month)) * 12 +
          (EXTRACT(MONTH FROM current_month) - EXTRACT(MONTH FROM prev_month))
      ) = 1
)

-- Step 4: Calculate Roll Rates & Cure Rates (% of loans and % of principal transitioning)
SELECT
    prev_bucket AS starting_bucket,
    current_bucket AS ending_bucket,
    movement_type,
    COUNT(DISTINCT loan_id) AS loans_transitioned,
    SUM(COUNT(DISTINCT loan_id)) OVER (PARTITION BY prev_bucket) AS total_loans_in_starting_bucket,
    ROUND(
        (COUNT(DISTINCT loan_id) * 100.0) / 
        NULLIF(SUM(COUNT(DISTINCT loan_id)) OVER (PARTITION BY prev_bucket), 0), 
        2
    ) AS loan_transition_rate_pct,
    ROUND(SUM(prev_principal), 2) AS exposed_principal_transitioned,
    ROUND(
        (SUM(prev_principal) * 100.0) / 
        NULLIF(SUM(SUM(prev_principal)) OVER (PARTITION BY prev_bucket), 0), 
        2
    ) AS principal_transition_rate_pct
FROM valid_consecutive_transitions
GROUP BY 1, 2, 3, prev_rank, current_rank
ORDER BY prev_rank ASC, current_rank ASC;

