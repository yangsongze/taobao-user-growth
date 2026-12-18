# Production pipeline (`src/userbehavior`)

The notebooks explain and explore; this package runs the same pipeline from the command line, with no notebook open. It runs the SQL files in `sql/` (one version of each query, shared with the notebooks) and does not depend on the notebooks, nor they on it.

## Setup

```bash
conda activate universe          # environment.yml
pip install -e .                 # from the repository root: makes `python -m userbehavior` available
```

Without installing: `PYTHONPATH=src python -m userbehavior ...` from the repository root.

Close every notebook that holds a Spark session first: the Hive metastore (Derby, `data/metastore_db`) allows one session at a time.

## Commands

| Command | What it does | Output |
|---|---|---|
| `python -m userbehavior build` | ODS (from `data/raw/UserBehavior.csv`) → DWD → DWS → ADS snapshots 2017-12-01 … 2017-12-03 | Hive tables |
| `python -m userbehavior build-ads --dt D` | ADS tables (tags, sample, intent, view) for one snapshot | Hive partitions `dt = D` |
| `python -m userbehavior train --train-dt 2017-12-01 --test-dt 2017-12-02` | fit the final LightGBM (set D, notebook 07 settings), store the expected performance range | `models/production/` (previous model → `models/archive/`) |
| `python -m userbehavior score --dt D` | score every user of snapshot D | `ads_user_score_df` partition `dt = D` |
| `python -m userbehavior monitor --dt D` | data quality, drift, and performance once D + 1 is loaded | `reports/monitor_D.json` + summary |
| `python -m userbehavior daily --dt D` | the nightly job (below) | all of the above for D |

Every build step skips tables and partitions that already exist (`--force` rebuilds), so a failed run can simply be re-run.

### The nightly job

`daily --dt D` runs once the events of day D are in DWD/DWS:

1. build the ADS snapshot D;
2. score it: the scores marketing uses the next day;
3. **morning monitoring** of D: data quality, importance-weighted PSI, score PSI (outcomes still unknown);
4. snapshot D − 1's outcome day is D, which has now happened: re-run its monitoring **with performance** (AUC against the expected range, calibration).

On this dataset, the full sequence is:

```bash
python -m userbehavior build
python -m userbehavior train --train-dt 2017-12-01 --test-dt 2017-12-02
python -m userbehavior daily --dt 2017-12-03      # scores 12-03 (performance pending) and checks 12-02 (outcomes known)
```

## Monitoring rules (from notebook 09)

| Check | Role | Warn | Alarm |
|---|---|---|---|
| Data quality (counts, NULLs, ranges, lags = 7-day totals, row count vs previous day) | morning status | – | any check fails |
| Importance-weighted PSI, score PSI | morning status | ≥ 0.1 | ≥ 0.25 |
| Model AUC | performance status | – | below the expected 95% range |
| Actual buy rate / mean score | performance status | outside 0.95–1.05 | outside 0.9–1.1 |
| Per-feature PSI / KS, domain classifier, model − rule gap | diagnostics only | – | – |

Thresholds and all other settings are in `config.py`.

## Modules

| Module | Contents |
|---|---|
| `config.py` | paths, dates, feature lists, LightGBM settings, monitoring thresholds |
| `spark.py` | Spark session (bound to 127.0.0.1), SQL file runner with `${D}` placeholders, partition helpers |
| `warehouse.py` | layer builds: ODS, DWD, DWS (full loads), ADS (per snapshot, with the tag-table check) |
| `features.py` | load a snapshot as pandas; label left unknown until D + 1 is loaded |
| `metrics.py` | AUC / KS / lift, bootstrap ranges, PSI, decile table |
| `train.py` | train + save the production model and its manifest |
| `score.py` | score a snapshot into `ads_user_score_df` |
| `monitor.py` | quality checks, drift, domain classifier, performance, status and decision |
| `cli.py` | the commands above |

## Tests

```bash
pytest          # metrics, PSI, SQL splitting and data quality checks; no Spark needed, a few seconds
```

The whole pipeline (build → train → daily) was also run end to end on a small synthetic copy of the dataset (4,000 users) with the real SQL files.

## Limits

- DWD and DWS are loaded in full (all days in one dynamic-partition insert), as in the notebooks. A real daily job would load only day D into them.
- One labelled snapshot after training (12-02) and one unlabelled (12-03): enough to run the loop, not to see a trend.
