# Taobao User Behaviour: Hive-SQL Warehouse, User Tags and Purchase-Propensity Model

An end-to-end data-mining project on **100 million Taobao user events**: a layered Hive-SQL warehouse on Spark (ODS → DWD → DWS → ADS), a daily user-tag table, business analysis, a next-day purchase-propensity model, an evaluation of what limits it, and daily monitoring, packaged as a command-line production pipeline.

**Headline results**
- **Warehouse:** 100.1M raw events → 9 daily partitions of clean events → user-day summaries → daily user snapshots (~988K users each), every layer checked against the one below.
- **Model:** LightGBM on 62 features predicts who buys tomorrow with **AUC 0.634** and **lift 1.92 in the top 10%**, against AUC 0.572 / lift 1.46 for a hand-written rule. Targeting the top 30% of users reaches **44.9%** of next-day buyers.
- **Why not higher:** with the first feature sets, 7.4% of users shared their exact feature row with someone who made the opposite choice. Targeted feature engineering raised AUC from 0.624 to 0.634; tuning, other model families and more capacity add nothing, so the ceiling comes from the information in the data, not the model.
- **Monitoring:** daily checks of data quality, drift and performance. Tested against real outcomes, the first alarm rules raised two false alarms; the corrected rules are what the production pipeline uses.

---

## Data

[UserBehavior dataset](https://tianchi.aliyun.com/dataset/649) from Alibaba Tianchi: a sample of Taobao users and all their behaviour from 25 Nov to 3 Dec 2017.

| Column | Meaning |
|---|---|
| `user_id`, `item_id`, `category_id` | anonymised IDs |
| `behavior_type` | `pv` (view), `cart`, `fav` (favourite), `buy` |
| `timestamp` | Unix seconds |

- 100,150,807 rows, 987,994 users, ~4.2M items, ~9.4K categories.
- Behaviour mix: 89.6% views, 5.5% carts, 2.9% favourites, 2.0% purchases.
- **No prices, demographics or item attributes**, which limits what any model can learn.
- **Highly engaged sample:** 72% of users are active on the first day and 68% buy within the 9 days.

## Architecture

```mermaid
flowchart LR
    CSV[UserBehavior.csv] --> ODS[ods_user_behavior<br/>raw copy]
    ODS --> DWD[dwd_user_behavior_di<br/>clean events]
    DWD --> DWS1[dws_user_behavior_1d<br/>user x day]
    DWD --> DWS2[dws_user_category_1d<br/>user x category x day]
    DWS1 --> TAG[ads_user_tag_df<br/>daily user tags]
    DWS2 --> TAG
    TAG --> SAMPLE[ads_model_sample<br/>tags + daily lags + label]
    DWS1 --> SAMPLE
    DWD --> INTENT[ads_user_intent_df<br/>purchase intent]
    DWD --> VIEW[ads_user_view_df<br/>what was viewed, when]
    DWS2 --> VIEW
    SAMPLE --> MODEL[LightGBM, set D]
    INTENT --> MODEL
    VIEW --> MODEL
    MODEL --> SCORE[ads_user_score_df<br/>daily scores]
    SCORE --> MON[monitoring report]
```

All tables are Hive tables stored as Parquet, partitioned by `dt` (Beijing date), and loaded with `INSERT OVERWRITE`, so every load is idempotent: re-running a day replaces it.

| Layer | Table | Grain | Rows | Notes |
|---|---|---|---|---|
| ODS | `ods_user_behavior` | event | 100,150,807 | untouched copy of the CSV |
| DWD | `dwd_user_behavior_di` | event | 100,095,182 | dropped 55,576 out-of-window rows and 49 exact duplicates; timestamps in Beijing time |
| DWS | `dws_user_behavior_1d` | user × day | 6,968,544 | counts and distinct items/categories per behaviour |
| DWS | `dws_user_category_1d` | user × category × day | 37,670,896 | behaviour counts per category |
| ADS | `ads_user_tag_df` | user × snapshot day | 706,641 → 987,991 per day | 20 tags, 9 daily snapshots |
| ADS | `ads_model_sample` | user × snapshot day | ~988K per day | 14 tags + 28 daily lags + label, D = 1–3 Dec |
| ADS | `ads_user_intent_df` | user × snapshot day | ~988K per day | 9 purchase-intent features, D = 1–3 Dec |
| ADS | `ads_user_view_df` | user × snapshot day | ~988K per day | 11 view features, D = 1–3 Dec |
| ADS | `ads_user_score_df` | user × snapshot day | ~988K per day | production scores (written by `src/`) |

**Snapshot rule:** partition `dt = D` uses only data up to the end of day D, so a snapshot never sees the future. 7-day tags need a full 7-day window, which exists from 1 Dec. The label of snapshot D is "bought on D + 1", so the 3 Dec snapshot has no label (4 Dec isn't in the data).

### User tags (`ads_user_tag_df`)

| Group | Tags |
|---|---|
| Activity | `active_days_7d`, `last_active_dt`, `days_since_active` |
| Volume | views / carts / favourites / purchases in the last 7 days |
| Conversion | cart and buy rate per view, smoothed towards the population rate (k = 10) and capped at 1; `abnormal_carter` / `abnormal_buyer` flag users whose carts or buys far exceed their views |
| RFM | days since last purchase (R), buying days (F), distinct categories bought (M, a proxy because there are no prices); `rfm_score` such as `545` |
| Lifecycle | `active` / `cooling` / `dormant` by days since last activity |
| Preference | `fav_category_id`: most-viewed category in 7 days, with deterministic tie-breaks |

## Analysis findings (`06_analysis.ipynb`)

- **The 2 Dec spike comes from more users, not more activity per user.** Daily active users jump 31% (740K → 970K) and stay there, while views and purchases per user stay flat. This is consistent with a Double 12 warm-up, though the data can't prove the cause.
- **Carting is optional.** 33.5% of daily viewers cart and 18.5% buy, but 54.8% of same-day buyers didn't cart that day, so a strict view → cart → buy funnel misses most purchases.
- **Few champions, many one-off buyers.** 44.9% of buyers bought on one day only, and recent frequent buyers are 8.6%. The largest RFM group (13.2%) is one-time buyers from 6–7 days earlier, a natural win-back audience.
- **Categories are concentrated but long-tailed.** The top 1% of categories (70) take 38.7% of purchases and the top 10% take 80.5%.
- **Evening reach, daytime intent.** Activity peaks at 21:00–22:00, but conversion peaks at 10:00 (2.95 vs 1.40 purchases per 100 views at 05:00).

## Model: next-day purchase propensity (`07_model.ipynb`)

**Business use:** each morning, score every known user on the chance they buy tomorrow, so marketing can target the top of the list.

**Design**
- **Label:** 1 if the user buys on D + 1. Users who don't visit count as 0, not missing, because a morning campaign can't know who will visit.
- **Population:** every user seen up to D.
- **Split:** out-of-time. Train on snapshot 1 Dec (label: buys on 2 Dec), test on snapshot 2 Dec (label: buys on 3 Dec), 987,990 users. Base rate 17.5%, so the maximum possible lift@10% is 5.7. 10% of the training users are held out for early stopping and tuning.
- **Models:** a rule baseline (`cart_lag1 + buy_lag1`), logistic regression (no penalty, L1, L2), LightGBM and XGBoost.

### Why more features were needed

Before modelling further, the notebook checks how many users **no model could tell apart**: users who share their exact feature row with others, where some bought the next day and some didn't.

| Feature set | Users sharing their exact row | In groups with different outcomes | Share of buyers in such groups |
|---|---|---|---|
| A: 14 ADS tags | 56.0% | 40.7% | 46.4% |
| B: A + 28 daily lags | 7.4% | 4.8% | 6.4% |
| C: B + 9 intent features | 0.0% | 0.0% | 0.0% |

So features were added in two targeted rounds:
- **Set C, purchase intent (9):** open carts and favourites, open-cart items viewed again on D, hours since the last event and the last cart, evening activity on D, and how often other users buy the items this user carted.
- **Set D, view behaviour (11):** for light users who view but never cart: how often other users buy the items and categories this user viewed (also the last item viewed), item popularity, repeat views, how concentrated their views are in one category, number of categories viewed on D, the hour of the last event and morning views on D.

Each round raised LightGBM's test AUC: **0.624 (B) → 0.630 (C) → 0.634 (D)**, with smaller gains each time.

### Results (test day, set D = 14 + 28 + 9 + 11 = 62 features)

| Model | AUC | KS | Lift@10% |
|---|---|---|---|
| Rule: `cart_lag1 + buy_lag1` | 0.572 | 0.126 | 1.46 |
| Logistic regression (none / L2 / L1) | 0.629 | 0.184 | 1.88 |
| **LightGBM (final model)** | **0.634** | **0.191** | **1.92** |
| XGBoost | 0.634 | 0.190 | 1.92 |
| LightGBM, Optuna-tuned (50 trials) | 0.634 | 0.190 | 1.92 |

- **Features mattered more than the algorithm:** two feature rounds added +0.010 AUC; boosted trees add +0.005 over logistic regression, and tuning adds nothing (validation +0.0006, test unchanged). The original settings are kept.
- **No overfitting:** train 0.643, validation 0.626, test 0.634.
- **Purchase habit is the strongest signal, but the new features carry real weight.** By LightGBM gain: ADS tags 58%, view features 16.5%, intent features 14.8%, daily lags 10.7%. Top features: `m_buy_cate_cnt`, `f_buy_days`, `buy_rate_7d` (habit), then `hours_since_last_cart` (intent) and `view_item_conv_avg` (view).
- **Coefficients of collinear features can't be read one by one:** the lags add up exactly to the 7-day totals and overlap with open-cart counts, so the effect is split across correlated columns. Predictions are unaffected.

**Business view (LightGBM deciles)**

| Target | Buy rate | Share of all next-day buyers reached |
|---|---|---|
| Top 10% | 33.6% (1.92× average) | 19.2% |
| Top 30% | – | 44.9% |
| Bottom 10% | 8.3% (0.47× average) | – |

## Evaluation: is the model the limit, or the data? (`08_model_eval.ipynb`)

Three tests, each designed so that "the model learns poorly" and "the data can't be separated" predict different outcomes:

| Test | Result | Reading |
|---|---|---|
| **Capacity curve:** LightGBM from 2 to 1,024 leaves per tree | Train AUC 0.62 → 0.96; validation peaks at 0.626 around 16–128 leaves, then falls. Even 2-leaf trees reach 0.622 | Extra capacity memorises training users; most of the signal is simple and additive |
| **Model families** on the same 200k / 100k users | LightGBM 0.632, random forest 0.632, logistic regression 0.630, MLP 0.619, kNN 0.609; score rank correlation 0.91–0.96 among the top three | No family finds more; very different models read the same signal |
| **Leftover signal:** a second model trained on the final model's mistakes | Validation AUC unchanged (0.6259), test 0.6343 vs 0.6344 | Nothing learnable left in the errors |

**Conclusion:** with set D, the ceiling of about 0.63 comes from the information in the features, not the model. Further gains would need information the log doesn't contain (prices, discounts, item attributes, demographics, longer history). More data adds little: LightGBM on all 889k users is only +0.004 AUC above the same model on 200k.

## Monitoring (`09_model_monitoring.ipynb`)

**Goal:** decide each day whether the model's scores can be used for targeting, and detect when the model needs fixing, using only what would be known on that day. The model is trained on snapshot 1 Dec; snapshot 2 Dec is "yesterday" (outcomes known), snapshot 3 Dec is "today" (outcomes unknown).

| | Snapshot 2 Dec (outcome: 3 Dec) | Snapshot 3 Dec (outcome: 4 Dec) |
|---|---|---|
| Data quality | all checks pass | all checks pass |
| Features with PSI ≥ 0.25 | 4 | 5 |
| Domain classifier AUC | 0.89 | 0.91 |
| Importance-weighted PSI | 0.035 | 0.062 |
| Score PSI | 0.015 | 0.026 |
| AUC (expected range 0.622–0.630) | 0.634 | unknown |
| **Verdict** | **model still performing** | **use the scores** |

**The users changed, but not in a way the model cares about.** Strongly drifting features all describe activity on day D (a traffic-spike day), and carry about 4% of the model's gain; the features it relies on stay below PSI 0.1. The domain classifier separates the days easily, partly because smoothed rates are recomputed from each day's window and shift every user slightly in the same direction, which leaves the ranking unchanged. Performance on 2 Dec confirms it: AUC is above the expected range.

**Other findings:** scores rank well but are about 5% too high (predicted 18.5% vs actual 17.5% in every decile), fixed by rescaling if probabilities are needed. The weakest segments are users inactive on D (AUC 0.58, 1.8% of users) and users with no purchase in 7 days (AUC 0.60, 36%).

**Alarm rules, corrected against real outcomes.** The first rules used every check as an alarm and raised two false alarms (the domain classifier, and a shrinking model − rule gap that came from the rule improving). The corrected rules:

| Check | Role | Warn | Alarm |
|---|---|---|---|
| Data quality | sets the status | – | any check fails |
| Importance-weighted PSI, score PSI | set the morning status | ≥ 0.1 | ≥ 0.25 |
| Actual buy rate / mean score | sets the status once outcomes arrive | outside 0.95–1.05 | outside 0.9–1.1 |
| Model AUC | sets the performance status | – | below the expected range |
| Raw feature PSI, domain classifier, model − rule gap | diagnostics: explain what changed | – | – |

Drift is a reason to look closer, not proof of a problem, and the reverse also holds (a day can lose AUC with no input drift), so performance on real outcomes is the final check.

## Production pipeline (`src/`)

The same pipeline as a command-line package, independent of the notebooks; it runs the SQL files in `sql/`. Details in [`src/README.md`](src/README.md).

```bash
python -m userbehavior build                                           # ODS -> DWD -> DWS -> ADS
python -m userbehavior train --train-dt 2017-12-01 --test-dt 2017-12-02 # -> models/production/
python -m userbehavior daily --dt 2017-12-03                           # nightly job
```

The nightly job builds snapshot D, scores it into `ads_user_score_df`, runs the morning checks for D, and re-checks D − 1 with performance now that its outcome day has happened. Each run writes `reports/monitor_<D>.json` with every number and its status, under the corrected rules above. Every step skips work that already exists, so a failed run can simply be re-run.

## Limitations
- **Nine days of data:** one training snapshot, one labelled test snapshot and one unlabelled snapshot. The training label day is the 2 Dec traffic spike.
- **An engaged-user sample** with a high purchase rate. Real e-commerce base rates are much lower.
- **No price data:** the RFM "M" is distinct categories bought, not money spent.
- **Users who first appear on D + 1 can't be scored on D** (9 and 1 buyers on the two labelled days). This is expected, not leakage.
- **Monitoring covers one labelled day after training:** enough to test the rules once, not to see a trend.
- **Production loads DWD and DWS in full**, as the notebooks do; a real daily job would load only day D.

## Repository layout

```
├── notebook/
│   ├── 01_eda.ipynb                 data quality: ranges, duplicates, behaviour mix
│   ├── 02_ods.ipynb                 CSV -> ods_user_behavior
│   ├── 03_dwd.ipynb                 cleaning and deduplication
│   ├── 04_dws.ipynb                 daily summaries and value checks
│   ├── 05_ads.ipynb                 user-tag design, tag dictionary, daily snapshots
│   ├── 06_analysis.ipynb            business analysis
│   ├── 07_model.ipynb               label, identical-rows check, feature sets C and D, models, tuning
│   ├── 08_model_eval.ipynb          is the model or the data the limit? (capacity, families, leftover signal)
│   └── 09_model_monitoring.ipynb    data quality, drift, performance, alarm rules
├── sql/
│   ├── dwd/  dws/  ads/             one *_ddl.sql and *_load.sql per table (+ *_check.sql)
│   └── ads/ads_model_sample_3d_*    3-day-window sample from an earlier experiment (not used)
├── src/
│   ├── README.md                    how to run the production pipeline
│   └── userbehavior/                config, spark, warehouse, features, metrics, train, score, monitor, cli
├── tests/                           unit tests for metrics and data quality checks (pytest, no Spark)
├── models/                          saved models (git-ignored)
├── reports/                         daily monitoring reports (git-ignored)
├── pyproject.toml
└── environment.yml
```

The notebooks are self-contained and do not import `src/`.

## How to run

1. **Requirements:** Java 17+, conda. `conda env create -f environment.yml`, `conda activate universe`, then `pip install -e .` from the repo root.
2. **Data:** download `UserBehavior.csv` from [Tianchi](https://tianchi.aliyun.com/dataset/649) to `data/raw/UserBehavior.csv` (`data/` is git-ignored).
3. **Either** run the notebooks in order (`01` → `09`), **or** the production pipeline:
   ```bash
   python -m userbehavior build
   python -m userbehavior train --train-dt 2017-12-01 --test-dt 2017-12-02
   python -m userbehavior daily --dt 2017-12-03
   ```
4. **Tests:** `pytest` (a few seconds, no Spark).

Only one Spark session can use the local Derby metastore at a time, so close other notebook kernels before running a command or a notebook.
