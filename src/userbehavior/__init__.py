"""Production pipeline for the Taobao UserBehavior purchase-propensity project.

Warehouse build (ODS -> DWD -> DWS -> ADS), model training, daily scoring and monitoring.
The SQL lives in sql/; this package only runs it. See `python -m userbehavior --help`.
"""
