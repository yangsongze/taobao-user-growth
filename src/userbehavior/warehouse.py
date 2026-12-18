"""Build the warehouse layers: ODS (raw CSV) -> DWD (clean events) -> DWS (daily summaries) -> ADS (snapshots).

ODS, DWD and DWS are loaded in full (dynamic partitions over all days, as in notebooks 02-04).
ADS tables are built one snapshot date D at a time with the same SQL files as the notebooks.
Every step skips work that already exists unless force=True, so a failed run can simply be re-run.
"""
import logging
import time

from pyspark.sql.types import LongType, StringType, StructField, StructType

from . import config
from .spark import date_range, has_partition, partitions, run_sql_file, sql_path, table_exists

log = logging.getLogger(__name__)

ODS_SCHEMA = StructType([
    StructField("user_id", LongType()),
    StructField("item_id", LongType()),
    StructField("category_id", LongType()),
    StructField("behavior_type", StringType()),
    StructField("time_stamp", LongType()),
])


def _timed(label, fn):
    t0 = time.time()
    fn()
    log.info("%s done in %.0fs", label, time.time() - t0)


def build_ods(spark, force=False):
    if table_exists(spark, "ods_user_behavior") and not force:
        log.info("ods_user_behavior exists: skipped")
        return
    if not config.RAW_CSV.exists():
        raise FileNotFoundError(f"raw data not found: {config.RAW_CSV} (see README for the download)")

    def load():
        df = spark.read.csv(str(config.RAW_CSV), schema=ODS_SCHEMA, header=False)
        df.write.mode("overwrite").format("parquet").saveAsTable("ods_user_behavior")

    _timed("ods_user_behavior", load)


def _build_full(spark, table, force):
    """DDL + full load of a table partitioned by event date (all days in one dynamic-partition insert)."""
    expected = date_range(config.FIRST_DT, config.LAST_DT)
    if not force and partitions(spark, table) == expected:
        log.info("%s has all %d partitions: skipped", table, len(expected))
        return
    run_sql_file(spark, sql_path(table, "ddl"))
    _timed(table, lambda: run_sql_file(spark, sql_path(table, "load")))
    got = partitions(spark, table)
    if got != expected:
        raise RuntimeError(f"{table}: expected partitions {expected[0]}..{expected[-1]}, got {got}")


def build_dwd(spark, force=False):
    _build_full(spark, "dwd_user_behavior_di", force)


def build_dws(spark, force=False):
    for table in ["dws_user_behavior_1d", "dws_user_category_1d"]:
        _build_full(spark, table, force)


def build_ads(spark, dt, force=False):
    """All ADS tables for snapshot date D, in dependency order (tags first)."""
    if not has_partition(spark, "dws_user_behavior_1d", dt):
        raise RuntimeError(f"dws_user_behavior_1d has no partition {dt}: load events for that day first")
    for table in config.ADS_TABLES:
        run_sql_file(spark, sql_path(table, "ddl"))
        if has_partition(spark, table, dt) and not force:
            log.info("%s dt=%s exists: skipped", table, dt)
            continue
        _timed(f"{table} dt={dt}", lambda t=table: run_sql_file(spark, sql_path(t, "load"), D=dt))
        if table == "ads_user_tag_df":
            check = run_sql_file(spark, sql_path(table, "check"), D=dt).first().asDict()
            log.info("ads_user_tag_df dt=%s check: %s", dt, check)
            if check["total_rows"] != check["distinct_users"] or check["rates_over_1"] or check["null_7d_tags"]:
                raise RuntimeError(f"ads_user_tag_df dt={dt} failed its check: {check}")


def build_all(spark, ads_first=config.FIRST_FULL_WINDOW_DT, ads_last=config.LAST_DT, force=False):
    """Whole warehouse: ODS, DWD, DWS, then ADS for every snapshot in [ads_first, ads_last]."""
    build_ods(spark, force)
    build_dwd(spark, force)
    build_dws(spark, force)
    for dt in date_range(ads_first, ads_last):
        build_ads(spark, dt, force)
