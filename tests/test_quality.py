"""The data quality checks pass on a clean snapshot and catch planted errors (no Spark needed)."""
import numpy as np
import pandas as pd

from userbehavior import config
from userbehavior.monitor import level, quality_checks, worst


def clean_snapshot(n=500, seed=0):
    rng = np.random.default_rng(seed)
    df = pd.DataFrame({"user_id": np.arange(n)})
    for b in ["pv", "cart", "fav", "buy"]:
        lags = rng.poisson(2 if b == "pv" else 0.3, size=(n, 7))
        for k in range(7):
            df[f"{b}_lag{k + 1}"] = lags[:, k]
        df[f"{b}_cnt_7d"] = lags.sum(axis=1)                    # lags add up to the 7-day total
    for f in config.FEATURES:
        if f in df:
            continue
        if f in config.RATE01_COLS:
            df[f] = rng.random(n)
        elif f in config.HOUR_COLS:
            df[f] = rng.uniform(0, 168, n)
        elif f == "last_event_hour":
            df[f] = rng.integers(-1, 24, n)
        elif f == "active_days_7d":
            df[f] = rng.integers(0, 8, n)
        else:
            df[f] = rng.poisson(1, n)
    df["label"] = rng.integers(0, 2, n)
    return df


def failed(checks):
    return {k for k, c in checks.items() if not c["passed"]}


def test_clean_snapshot_passes():
    assert failed(quality_checks(clean_snapshot(), prev_rows=500)) == set()


def test_planted_errors_are_caught():
    df = clean_snapshot()
    df.loc[0, "pv_cnt_7d"] = -1                                 # negative count (also breaks the lag sum)
    df.loc[1, "buy_rate_7d"] = 1.3                              # rate above 1
    df.loc[2, "hours_since_last_cart"] = 200                    # hours out of range
    df.loc[3, "user_id"] = 4                                    # duplicate user
    df.loc[5, "view_item_conv_avg"] = np.nan                    # unexpected NULL
    assert failed(quality_checks(df)) == {"negative counts", "lags not adding up to 7-day totals",
                                          "rates outside [0, 1]", "hours outside [0, 168]",
                                          "duplicate users", "NULL cells (other features)"}


def test_row_count_change_and_rate_nulls():
    df = clean_snapshot()
    assert "rows vs previous day" in failed(quality_checks(df, prev_rows=1_000))   # half yesterday's users
    df.loc[:20, "buy_rate_7d"] = np.nan                                          # 4% NULL rates
    assert "NULL share, cart/buy rate" in failed(quality_checks(df))


def test_status_levels():
    assert level(0.05, 0.1, 0.25) == "OK"
    assert level(0.12, 0.1, 0.25) == "warn"
    assert level(0.30, 0.1, 0.25) == "alarm"
    assert worst("OK", "warn", "OK") == "warn"
