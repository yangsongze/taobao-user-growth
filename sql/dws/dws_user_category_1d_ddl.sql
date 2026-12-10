CREATE TABLE IF NOT EXISTS dws_user_category_1d (
    user_id       BIGINT    COMMENT 'user ID',
    category_id   BIGINT    COMMENT 'category ID',
    pv_cnt        BIGINT    COMMENT 'page views count per user-category per day',
    buy_cnt       BIGINT    COMMENT 'buy count per user-category per day',
    fav_cnt       BIGINT    COMMENT 'favorite count per user-category per day',
    cart_cnt      BIGINT    COMMENT 'cart count per user-category per day'
)
COMMENT 'DWS: per-user-category daily behaviour summary from dwd_user_behavior_di'
PARTITIONED BY (dt STRING COMMENT 'event date yyyy-MM-dd, Asia/Shanghai')
STORED AS PARQUET