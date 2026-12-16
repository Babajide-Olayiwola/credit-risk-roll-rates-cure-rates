# Credit Risk Roll Rate & Cure Rate Transition Matrix (PostgreSQL)

## 📌 Overview
A PostgreSQL delinquency transition model tracking month-over-month **Roll Rates (Forward Flow)** and **Cure Rates (Recovery)** across six delinquency buckets (`Current` through `181+ DPD`). Built using `LAG()` window functions to quantify portfolio migration for collections strategy and IFRS 9 Expected Credit Loss (ECL) modeling.

## 🛠️ How the SQL Pipeline Works (`roll_cure_rate_analysis.sql`)

- **1. `monthly_snapshots`:** Deduplicates daily DPD logs down to one month-end snapshot per loan using `DISTINCT ON` + `ORDER BY ... DESC` and assigns standardized `bucket_rank` severity tiers (`0` to `5`).
- **2. `monthly_transitions`:** Uses `LAG() OVER (PARTITION BY loan_id ORDER BY obs_month)` to align each loan's previous month (`t - 1`) and current month (`t`) buckets and principal balances on the same row.
- **3. `valid_consecutive_transitions`:** Enforces a strict 1-month calendar interval (`= 1`) to eliminate artificial jumps from skipped snapshots and classifies every movement (`Full Cure`, `Partial Improvement`, `Stayed in Same Bucket`, or `Roll Forward`).
- **4. Transition Matrix Output:** Uses window denominators (`SUM(...) OVER (PARTITION BY prev_bucket)`) to calculate both loan-count and principal-weighted transition percentages.

## 📊 Key Portfolio Insights & Recommendations

- **High Early Cure Window (`1–30 DPD`):** **60.99%** of loans (**61.61%** by principal / **₦301.98M**) in `1–30 DPD` cured fully back to `Current`, while **19.79%** rolled forward into `31+ DPD`.
- **The 30-Day Cliff (`31–60 DPD`):** Once loans enter `31–60 DPD`, full cure rates plunge to **11.80%** (**11.47%** by principal) and forward roll into `61–90 DPD` accelerates to **26.83%** (**₦56.42M**).
- **Late-Stage Write-Off Flow (`91–180 DPD`):** **47.02%** of loans (**₦34.38M**) rolled forward into `181+ DPD` with **0% full cures**.
- **Recommended Action:** Concentrate high-touch digital/voice collections outreach between **Days 15–29 DPD** before accounts cross the 30-day cure cliff, and accelerate restructuring/legal handoffs for `61–90 DPD` balances.
