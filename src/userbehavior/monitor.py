"""Daily monitoring of snapshot D, with the corrected rules from notebook 09.

Morning (no outcomes yet):  data quality + importance-weighted PSI + score PSI  -> morning status
Once outcomes arrive:       model AUC vs the expected range + calibration       -> performance status
Diagnostics only:           per-feature PSI / KS, domain classifier, model - rule gap (explain what changed)

Writes reports/monitor_<D>.json and returns the same dict.
"""
import json
import logging
from datetime import datetime

import lightgbm as lgb
import numpy as np
import pandas as pd
from scipy.stats import ks_2samp
from sklearn.metrics import roc_auc_score
from sklearn.model_selection import StratifiedKFold, cross_val_predict

from . import config
from .features import load_snapshot, outcome_available
from .metrics import performance, psi
from .score import add_scores
from .spark import has_partition, shift_date
from .train import load_model

log = logging.getLogger(__name__)
LEVELS = ["OK", "warn", "alarm"]


def level(value, warn, alarm):
    return "alarm" if value >= alarm else "warn" if value >= warn else "OK"


def worst(*statuses):
    return max(statuses, key=LEVELS.index)


# ---------------------------------------------------------------- data quality
def quality_checks(raw, prev_rows=None):
    """Checks that cannot fail in correctly built data. Returns {check: {"value": ..., "passed": bool}}."""
    c = {"rows": (len(raw), len(raw) > 0)}
    if prev_rows:
        ratio = len(raw) / prev_rows
        c["rows vs previous day"] = (round(ratio, 4), 0.9 <= ratio <= 1.1)
    count_checks = {
        "duplicate users": raw["user_id"].duplicated().sum(),
        "NULL cells (other features)": raw[[f for f in config.FEATURES if f not in config.RATE_NULL_COLS]].isna().sum().sum(),
        "negative counts": (raw[config.NONNEG_COLS] < 0).sum().sum(),
        "rates outside [0, 1]": ((raw[config.RATE01_COLS] < 0) | (raw[config.RATE01_COLS] > 1)).sum().sum(),
        "hours outside [0, 168]": ((raw[config.HOUR_COLS] < 0) | (raw[config.HOUR_COLS] > 168)).sum().sum(),
        "last_event_hour outside [-1, 23]": (~raw["last_event_hour"].between(-1, 23)).sum(),
        "active_days_7d outside [0, 7]": (~raw["active_days_7d"].between(0, 7)).sum(),
        "lags not adding up to 7-day totals": sum(
            (raw[[f"{b}_lag{k}" for k in range(1, 8)]].sum(axis=1) != raw[f"{b}_cnt_7d"]).sum()
            for b in ["pv", "cart", "fav", "buy"]),
    }
    for name, n in count_checks.items():
        c[name] = (int(n), int(n) == 0)
    share = float(raw["buy_rate_7d"].isna().mean())
    c["NULL share, cart/buy rate"] = (round(share, 4), share < 0.01)
    return {k: {"value": v, "passed": bool(ok)} for k, (v, ok) in c.items()}


# ---------------------------------------------------------------- drift
def feature_drift(ref, cur, gain_share, ks_sample=config.KS_SAMPLE, seed=0):
    """Per-feature PSI, KS and importance-weighted PSI (PSI x the feature's share of the model's gain)."""
    rng = np.random.default_rng(seed)
    ri = rng.choice(len(ref), min(ks_sample, len(ref)), replace=False)
    ci = rng.choice(len(cur), min(ks_sample, len(cur)), replace=False)
    rows = {}
    for f in config.FEATURES:
        rows[f] = {"gain_share": gain_share[f],
                   "PSI": psi(ref[f], cur[f]),
                   "KS": float(ks_2samp(ref[f].values[ri], cur[f].values[ci], method="asymp").statistic)}
    t = pd.DataFrame(rows).T
    t["weighted_PSI"] = t["gain_share"] * t["PSI"]
    return t


def domain_classifier(ref, cur, n=config.DOMAIN_SAMPLE, seed=0):
    """Can a model tell the reference day's users from today's? Cross-validated AUC and top features."""
    rng = np.random.default_rng(seed)
    n = min(n, len(ref), len(cur))
    X = pd.concat([ref[config.FEATURES].iloc[rng.choice(len(ref), n, replace=False)],
                   cur[config.FEATURES].iloc[rng.choice(len(cur), n, replace=False)]], ignore_index=True)
    y = np.r_[np.zeros(n), np.ones(n)]
    clf = lgb.LGBMClassifier(n_estimators=200, learning_rate=0.1, num_leaves=31, random_state=seed, verbose=-1)
    p = cross_val_predict(clf, X, y, cv=StratifiedKFold(3, shuffle=True, random_state=seed),
                          method="predict_proba")[:, 1]
    clf.fit(X, y)
    imp = pd.Series(clf.booster_.feature_importance("gain"), index=config.FEATURES)
    imp = (imp / imp.sum()).sort_values(ascending=False)
    return float(roc_auc_score(y, p)), {k: round(float(v), 4) for k, v in imp.head(8).items()}


# ---------------------------------------------------------------- report
def monitor(spark, dt, model_dir=config.MODEL_DIR, report_dir=config.REPORT_DIR, with_domain=True):
    model, man = load_model(model_dir)
    th = config.THRESHOLDS

    raw = load_snapshot(spark, dt)
    cur = add_scores(raw, model, man)
    ref = add_scores(load_snapshot(spark, man["train_dt"]), model, man)
    prev_dt = shift_date(dt, -1)
    prev_rows = (spark.table("ads_model_sample").where(f"dt = '{prev_dt}'").count()
                 if has_partition(spark, "ads_model_sample", prev_dt) else None)

    # 1. data quality
    dq = quality_checks(raw, prev_rows)
    dq_pass = all(c["passed"] for c in dq.values())

    # 2. drift vs the training snapshot
    drift = feature_drift(ref, cur, man["gain_share"])
    weighted_psi = float(drift["weighted_PSI"].sum())
    score_psi = psi(ref["score"], cur["score"])
    domain_auc, domain_top = domain_classifier(ref, cur) if with_domain else (None, None)

    morning = worst("OK" if dq_pass else "alarm",
                    level(weighted_psi, *th["weighted_psi"]),
                    level(score_psi, *th["score_psi"]))
    if not dq_pass:
        morning_decision = "don't use today's scores: keep yesterday's and fix the pipeline"
    elif morning == "alarm":
        morning_decision = "use with caution: check performance as soon as outcomes arrive"
    elif morning == "warn":
        morning_decision = "use, and watch"
    else:
        morning_decision = "use"

    def top(col):
        return {f: {k: round(float(v), 4) for k, v in r.items()}
                for f, r in drift.sort_values(col, ascending=False).head(10).iterrows()}

    report = {
        "dt": dt,
        "outcome_day": shift_date(dt, 1),
        "model_version": man["version"],
        "reference_dt": man["train_dt"],
        "generated_at": datetime.now().isoformat(timespec="seconds"),
        "users": len(cur),
        "data_quality": {"passed": dq_pass, "checks": dq},
        "drift": {
            "weighted_psi": round(weighted_psi, 4),
            "score_psi": round(score_psi, 4),
            "mean_score": round(float(cur["score"].mean()), 4),
            "training_buy_rate": round(man["train_buy_rate"], 4),
            "features_psi_over_0.25": int((drift["PSI"] >= 0.25).sum()),
            "top_by_psi": top("PSI"),
            "top_by_weighted_psi": top("weighted_PSI"),
            "domain_classifier_auc": None if domain_auc is None else round(domain_auc, 4),
            "domain_classifier_top_features": domain_top,
        },
        "morning_status": morning,
        "morning_decision": morning_decision,
    }

    # 3. performance, once the outcome day has been loaded
    if outcome_available(spark, dt):
        exp = man["expected_range"]
        p = performance(cur["label"], cur["score"], cur["rule_score"])
        ratio = float(cur["label"].mean() / cur["score"].mean())          # actual / predicted
        auc_low = p["AUC"] < exp["AUC"][0]
        calib = level(abs(1 - ratio), *th["calibration_dev"])
        if auc_low:
            explained = ("rule also dropped: a harder day to predict" if p["rule AUC"] < exp["rule AUC"][0]
                         else "model alone dropped: the model has degraded")
        else:
            explained = None
        status = worst("alarm" if auc_low else "OK", calib)
        if auc_low and explained.startswith("model alone"):
            verdict = "retrain before the next campaign (or fall back to the rule)"
        elif auc_low:
            verdict = "hard day: keep the model, watch the next days"
        elif calib != "OK":
            verdict = f"ranking fine; scores off by {abs(1 - ratio):.0%}: rescale if probabilities are needed"
        else:
            verdict = "model still performing"
        report["performance"] = {
            "status": status,
            "verdict": verdict,
            "actual_buy_rate": round(float(cur["label"].mean()), 4),
            **{k: round(v, 4) for k, v in p.items()},
            "expected_AUC_range": [round(v, 4) for v in exp["AUC"]],
            "actual_over_predicted": round(ratio, 4),
            "calibration_status": calib,
            "drop_explained_by": explained,
        }
    else:
        report["performance"] = {"status": "pending", "verdict": f"outcomes arrive after {shift_date(dt, 1)}"}

    report_dir.mkdir(parents=True, exist_ok=True)
    path = report_dir / f"monitor_{dt}.json"
    path.write_text(json.dumps(report, indent=1, default=float))
    log.info("monitor %s: morning %s (weighted PSI %.3f, score PSI %.3f) | performance %s -> %s",
             dt, morning, weighted_psi, score_psi, report["performance"]["status"], path)
    return report
