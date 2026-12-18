"""Score every user of snapshot D with the production model and write ads_user_score_df (dt = D)."""
import logging

import pandas as pd

from . import config
from .features import load_snapshot, prepare
from .spark import run_sql_file, sql_path
from .train import load_model

log = logging.getLogger(__name__)


def add_scores(df, model, manifest):
    """Prepared snapshot + model score column."""
    out = prepare(df)
    out["score"] = model.predict_proba(out[manifest["features"]])[:, 1]
    return out


def score(spark, dt, model_dir=config.MODEL_DIR):
    model, manifest = load_model(model_dir)
    scored = add_scores(load_snapshot(spark, dt), model, manifest)

    out = pd.DataFrame({"user_id": scored["user_id"].astype("int64"),
                        "score": scored["score"].astype(float),
                        "rule_score": scored["rule_score"].astype(float),
                        "model_version": manifest["version"]})
    run_sql_file(spark, sql_path(config.SCORE_TABLE, "ddl"))
    spark.createDataFrame(out).createOrReplaceTempView("_scores")
    spark.sql(f"""
        INSERT OVERWRITE TABLE {config.SCORE_TABLE} PARTITION (dt = '{dt}')
        SELECT user_id, score, rule_score, model_version FROM _scores
    """)
    log.info("scored %s: %d users, mean score %.4f, model %s", dt, len(out), out["score"].mean(), manifest["version"])
    return scored
