"""Paths, dates, feature lists, model settings and monitoring thresholds for the production pipeline.

Everything that is a decision (which features, which LightGBM settings, which alarm thresholds) lives here,
so the other modules contain only logic.
"""
import os
from pathlib import Path

# ---------------------------------------------------------------- paths
# Repository root: src/userbehavior/config.py -> parents[2]. Override with USERBEHAVIOR_ROOT (used by the tests).
ROOT = Path(os.environ.get("USERBEHAVIOR_ROOT", Path(__file__).resolve().parents[2]))
SQL_DIR = ROOT / "sql"
RAW_CSV = ROOT / "data" / "raw" / "UserBehavior.csv"
WAREHOUSE_DIR = ROOT / "data" / "warehouse"
DERBY_HOME = ROOT / "data"                        # Hive metastore (Derby) lives in data/metastore_db
MODEL_DIR = ROOT / "models" / "production"        # the model currently used for scoring
ARCHIVE_DIR = ROOT / "models" / "archive"         # previous production models
REPORT_DIR = ROOT / "reports"                     # daily monitoring reports (JSON)

# ---------------------------------------------------------------- dates
FIRST_DT = "2017-11-25"          # first day of events in the dataset
LAST_DT = "2017-12-03"           # last day of events
FIRST_FULL_WINDOW_DT = "2017-12-01"   # first snapshot whose 7-day window lies fully inside the data
TIMEZONE = "Asia/Shanghai"
DRIVER_MEMORY = os.environ.get("USERBEHAVIOR_DRIVER_MEMORY", "8g")   # Spark driver memory

# ---------------------------------------------------------------- tables
ADS_TABLES = ["ads_user_tag_df", "ads_model_sample", "ads_user_intent_df", "ads_user_view_df"]   # build order
SCORE_TABLE = "ads_user_score_df"

# ---------------------------------------------------------------- features (set D, 62 features)
ADS_COLS = ["active_days_7d", "days_since_active", "pv_cnt_7d", "cart_cnt_7d", "fav_cnt_7d", "buy_cnt_7d",
            "cart_rate_7d", "buy_rate_7d", "abnormal_carter", "abnormal_buyer", "is_buyer",
            "r_days_since_buy", "f_buy_days", "m_buy_cate_cnt"]
LAG_COLS = [f"{b}_lag{k}" for b in ["pv", "cart", "fav", "buy"] for k in range(1, 8)]
INTENT_COLS = ["open_cart_cnt", "open_fav_cnt", "open_cart_revisit", "hours_since_last_event",
               "hours_since_last_cart", "evening_pv_d", "evening_cart_d", "cart_item_conv_avg", "cart_item_conv_max"]
VIEW_COLS = ["view_item_conv_avg", "view_item_conv_max", "last_view_item_conv", "view_cate_conv_avg",
             "view_item_popularity", "max_views_one_item", "repeat_view_items_d",
             "top_cate_share", "distinct_cate_d", "last_event_hour", "morning_pv_d"]
FEATURES = ADS_COLS + LAG_COLS + INTENT_COLS + VIEW_COLS          # 14 + 28 + 9 + 11 = 62
RATE_NULL_COLS = ["cart_rate_7d", "buy_rate_7d"]                  # NULL when a user has no views: filled with 0

# column groups used by the data quality checks
NONNEG_COLS = ["active_days_7d", "days_since_active", "pv_cnt_7d", "cart_cnt_7d", "fav_cnt_7d", "buy_cnt_7d",
               "r_days_since_buy", "f_buy_days", "m_buy_cate_cnt", *LAG_COLS,
               "open_cart_cnt", "open_fav_cnt", "open_cart_revisit", "evening_pv_d", "evening_cart_d",
               "view_item_popularity", "max_views_one_item", "repeat_view_items_d", "distinct_cate_d", "morning_pv_d"]
RATE01_COLS = ["cart_rate_7d", "buy_rate_7d", "cart_item_conv_avg", "cart_item_conv_max", "view_item_conv_avg",
               "view_item_conv_max", "last_view_item_conv", "view_cate_conv_avg", "top_cate_share"]
HOUR_COLS = ["hours_since_last_event", "hours_since_last_cart"]   # within [0, 168]

# ---------------------------------------------------------------- model (final settings from notebook 07)
LGBM_PARAMS = dict(objective="binary", learning_rate=0.05, num_leaves=31, min_child_samples=200,
                   subsample=0.8, subsample_freq=1, colsample_bytree=0.8,
                   n_estimators=2000, random_state=42, verbose=-1)
EARLY_STOPPING_ROUNDS = 50
VALID_SHARE = 0.10               # users held out of the training snapshot for early stopping
SEED = 42
BOOTSTRAP_ROUNDS = 200           # for the expected performance range

# ---------------------------------------------------------------- monitoring (corrected rules from notebook 09)
THRESHOLDS = {
    "weighted_psi": (0.10, 0.25),       # (warn, alarm): sets the morning status
    "score_psi": (0.10, 0.25),          # sets the morning status
    "calibration_dev": (0.05, 0.10),    # |1 - actual / predicted|: sets the status once outcomes arrive
}
DOMAIN_SAMPLE = 200_000                 # users per day for the domain classifier (diagnostic only)
KS_SAMPLE = 200_000                     # users per day for the KS statistic
