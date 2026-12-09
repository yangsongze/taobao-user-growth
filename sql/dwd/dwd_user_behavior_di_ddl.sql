CREATE TABLE IF NOT EXISTS dwd_user_behavior_di (
    user_id       BIGINT    COMMENT 'user ID',
    item_id       BIGINT    COMMENT 'item ID',
    category_id   BIGINT    COMMENT 'item category ID',
    behavior_type STRING    COMMENT 'pv / fav / cart / buy',
    time_stamp    BIGINT    COMMENT 'raw Unix seconds from ODS, kept for traceability',
    event_time    TIMESTAMP COMMENT 'event time, Asia/Shanghai'
)
COMMENT 'DWD: cleaned user behaviour events, deduplicated, filtered to 2017-11-25..2017-12-03 (Beijing time)'
PARTITIONED BY (dt STRING COMMENT 'event date yyyy-MM-dd, Asia/Shanghai')
STORED AS PARQUET
