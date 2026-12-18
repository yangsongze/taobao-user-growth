"""Load one snapshot (ADS sample + intent + view features) as a pandas DataFrame."""
import numpy as np

from . import config
from .spark import has_partition, shift_date


def outcome_available(spark, dt):
    """The label of snapshot D is 'bought on D + 1': known only once events of D + 1 are in DWS."""
    return has_partition(spark, "dws_user_behavior_1d", shift_date(dt, 1))


def load_snapshot(spark, dt):
    """One row per user with the 62 features and the label (NaN when D + 1 has not happened yet).

    Values are as stored: cart_rate_7d / buy_rate_7d may be NULL (use prepare() before scoring).
    """
    missing = [t for t in ["ads_model_sample", "ads_user_intent_df", "ads_user_view_df"]
               if not has_partition(spark, t, dt)]
    if missing:
        raise RuntimeError(f"snapshot {dt} is not built in {missing}: run `build-ads --dt {dt}` first")

    def part(table):
        return spark.table(table).where(f"dt = '{dt}'").toPandas()

    df = (part("ads_model_sample")
          .merge(part("ads_user_intent_df"), on=["user_id", "dt"], how="left", validate="one_to_one")
          .merge(part("ads_user_view_df"), on=["user_id", "dt"], how="left", validate="one_to_one"))
    if not outcome_available(spark, dt):
        df["label"] = np.nan          # the SQL fills 0 when D + 1 is missing; the outcome is really unknown
    return df


def prepare(df):
    """Copy ready for the model: NULL rates -> 0 (as in notebook 07), plus the rule score."""
    out = df.copy()
    out[config.RATE_NULL_COLS] = out[config.RATE_NULL_COLS].fillna(0.0)
    out["rule_score"] = (out["cart_lag1"] + out["buy_lag1"]).astype(float)
    return out
