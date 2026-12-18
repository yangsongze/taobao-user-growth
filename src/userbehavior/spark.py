"""Spark session and helpers for running the SQL files in sql/."""
import logging
from datetime import date, timedelta

from pyspark.sql import SparkSession

from . import config

log = logging.getLogger(__name__)


def get_spark(app_name="userbehavior", driver_memory=None):
    """Local Spark with the project's Hive metastore. Only one session can use the metastore at a time."""
    spark = (SparkSession.builder
             .appName(app_name)
             .master("local[*]")
             .config("spark.sql.warehouse.dir", str(config.WAREHOUSE_DIR))
             .config("spark.driver.extraJavaOptions", f"-Dderby.system.home={config.DERBY_HOME}")
             .config("spark.driver.memory", driver_memory or config.DRIVER_MEMORY)
             .config("spark.driver.maxResultSize", "4g")
             .config("spark.ui.showConsoleProgress", "false")
             .config("spark.sql.session.timeZone", config.TIMEZONE)
             .config("spark.hadoop.hive.exec.dynamic.partition.mode", "nonstrict")
             # bind to the loopback address: a changing network address (Wi-Fi, hotspot) breaks a running job
             .config("spark.driver.host", "127.0.0.1")
             .config("spark.driver.bindAddress", "127.0.0.1")
             .enableHiveSupport()
             .getOrCreate())
    spark.conf.set("spark.sql.execution.arrow.pyspark.enabled", "true")
    spark.sparkContext.setLogLevel("ERROR")
    return spark


def split_statements(sql_text):
    """Split a SQL script on ';' outside quotes and comments (DDL comments may contain ';')."""
    statements, buf = [], []
    in_quote = in_comment = False
    i = 0
    while i < len(sql_text):
        ch = sql_text[i]
        if in_comment:
            if ch == "\n":
                in_comment = False
            buf.append(ch)
        elif in_quote:
            buf.append(ch)
            if ch == "'":
                in_quote = False
        elif ch == "-" and sql_text[i:i + 2] == "--":
            in_comment = True
            buf.append(ch)
        elif ch == "'":
            in_quote = True
            buf.append(ch)
        elif ch == ";":
            statements.append("".join(buf))
            buf = []
        else:
            buf.append(ch)
        i += 1
    statements.append("".join(buf))

    def has_code(stmt):
        return any(line.strip() and not line.strip().startswith("--") for line in stmt.splitlines())

    return [s.strip() for s in statements if has_code(s)]


def render(path, **params):
    """Read a SQL file and fill in ${NAME} placeholders, e.g. render(path, D='2017-12-01')."""
    text = path.read_text()
    for key, value in params.items():
        text = text.replace("${" + key + "}", value)
    return text


def run_sql_file(spark, path, **params):
    """Run every statement of a SQL file; returns the DataFrame of the last one."""
    result = None
    for stmt in split_statements(render(path, **params)):
        result = spark.sql(stmt)
    return result


def sql_path(table, kind):
    """sql/<layer>/<table>_<kind>.sql, kind = ddl / load / check."""
    layer = table.split("_", 1)[0]
    return config.SQL_DIR / layer / f"{table}_{kind}.sql"


def table_exists(spark, table):
    return spark.catalog.tableExists(table)


def partitions(spark, table):
    """Sorted list of dt values of a table partitioned by dt (empty if the table doesn't exist)."""
    if not table_exists(spark, table):
        return []
    return sorted(r["partition"].split("=", 1)[1] for r in spark.sql(f"SHOW PARTITIONS {table}").collect())


def has_partition(spark, table, dt):
    return dt in partitions(spark, table)


def shift_date(dt, days):
    return (date.fromisoformat(dt) + timedelta(days=days)).isoformat()


def date_range(first, last):
    d, end = date.fromisoformat(first), date.fromisoformat(last)
    out = []
    while d <= end:
        out.append(d.isoformat())
        d += timedelta(days=1)
    return out
