"""Train the production model (LightGBM, set D) on one snapshot and save it with a manifest.

The manifest also stores what monitoring needs later: the training snapshot (drift reference), the training
buy rate, each feature's share of the model's gain, and the expected performance range (bootstrap on the
validation users the model never saw).
"""
import json
import logging
import shutil
from datetime import datetime

import joblib
import lightgbm as lgb
import numpy as np
from sklearn.model_selection import train_test_split

from . import config
from .features import load_snapshot, prepare
from .metrics import bootstrap_ranges, evaluate

log = logging.getLogger(__name__)


def load_model(model_dir=config.MODEL_DIR):
    manifest_path = model_dir / "manifest.json"
    if not manifest_path.exists():
        raise FileNotFoundError(f"no model in {model_dir}: run `train` first")
    manifest = json.loads(manifest_path.read_text())
    model = joblib.load(model_dir / manifest["model_file"])
    return model, manifest


def _archive_current(model_dir):
    """Move the current production model to models/archive/<version> before replacing it."""
    if not (model_dir / "manifest.json").exists():
        return
    version = json.loads((model_dir / "manifest.json").read_text())["version"]
    target = config.ARCHIVE_DIR / version
    target.parent.mkdir(parents=True, exist_ok=True)
    shutil.move(str(model_dir), str(target))
    log.info("previous model archived to %s", target)


def train(spark, train_dt, test_dt=None, model_dir=config.MODEL_DIR):
    df = load_snapshot(spark, train_dt)
    if df["label"].isna().any():
        raise RuntimeError(f"snapshot {train_dt} has no outcomes yet: train on a snapshot whose D + 1 is loaded")
    df = prepare(df)
    X, y = df[config.FEATURES], df["label"].astype(int).values

    tr, va = train_test_split(np.arange(len(df)), test_size=config.VALID_SHARE, stratify=y,
                              random_state=config.SEED)
    model = lgb.LGBMClassifier(**config.LGBM_PARAMS)
    model.fit(X.iloc[tr], y[tr], eval_X=(X.iloc[va],), eval_y=(y[va],), eval_metric="auc",
              callbacks=[lgb.early_stopping(config.EARLY_STOPPING_ROUNDS, verbose=False)])
    log.info("trained on %s: %d rows, best iteration %d", train_dt, len(tr), model.best_iteration_)

    p_va = model.predict_proba(X.iloc[va])[:, 1]
    valid = evaluate(y[va], p_va)
    expected = bootstrap_ranges(y[va], p_va, df["rule_score"].values[va], rounds=config.BOOTSTRAP_ROUNDS)
    log.info("valid: %s | expected AUC range %s", {k: round(v, 4) for k, v in valid.items()},
             [round(v, 4) for v in expected["AUC"]])

    gain = model.booster_.feature_importance("gain")
    gain_share = dict(zip(config.FEATURES, (gain / gain.sum()).round(6).tolist()))

    test = None
    if test_dt:
        t = load_snapshot(spark, test_dt)
        if t["label"].isna().any():
            raise RuntimeError(f"test snapshot {test_dt} has no outcomes yet")
        t = prepare(t)
        test = evaluate(t["label"], model.predict_proba(t[config.FEATURES])[:, 1])
        log.info("test %s: %s", test_dt, {k: round(v, 4) for k, v in test.items()})

    version = f"lgbm_{train_dt}_{datetime.now():%Y%m%d%H%M%S}"
    manifest = {
        "version": version,
        "trained_at": datetime.now().isoformat(timespec="seconds"),
        "model_file": "model.joblib",
        "train_dt": train_dt,
        "features": config.FEATURES,
        "params": config.LGBM_PARAMS,
        "best_iteration": int(model.best_iteration_),
        "n_train": int(len(tr)), "n_valid": int(len(va)),
        "train_buy_rate": float(y.mean()),
        "valid_metrics": valid,
        "expected_range": expected,          # 95% bootstrap interval on unseen training-day users
        "gain_share": gain_share,
        "test_dt": test_dt, "test_metrics": test,
    }

    _archive_current(model_dir)
    model_dir.mkdir(parents=True, exist_ok=True)
    joblib.dump(model, model_dir / "model.joblib")
    np.save(model_dir / "valid_users.npy", df["user_id"].values[va])
    (model_dir / "manifest.json").write_text(json.dumps(manifest, indent=1))
    log.info("model %s saved to %s", version, model_dir)
    return manifest
