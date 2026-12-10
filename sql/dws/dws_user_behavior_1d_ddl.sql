CREATE TABLE IF NOT EXISTS dws_user_behavior_1d (
    user_id       BIGINT    COMMENT 'user ID',
    pv_cnt        BIGINT    COMMENT 'page views count',
    buy_cnt       BIGINT    COMMENT 'buy count',
    fav_cnt       BIGINT    COMMENT 'favorite count',
    cart_cnt      BIGINT    COMMENT 'cart count',
    pv_item_cnt   BIGINT    COMMENT 'distinct item count for pv',
    buy_item_cnt  BIGINT    COMMENT 'distinct item count for buy',
    fav_item_cnt  BIGINT    COMMENT 'distinct item count for favorite',
    cart_item_cnt BIGINT    COMMENT 'distinct item count for cart',
    pv_cate_cnt   BIGINT    COMMENT 'distinct category count for pv',
    buy_cate_cnt  BIGINT    COMMENT 'distinct category count for buy',
    fav_cate_cnt  BIGINT    COMMENT 'distinct category count for favorite',
    cart_cate_cnt BIGINT    COMMENT 'distinct category count for cart',
    item_cnt      BIGINT    COMMENT 'distinct item count for all behaviors',
    cate_cnt      BIGINT    COMMENT 'distinct category count for all behaviors',
    first_event_time TIMESTAMP COMMENT 'first event time on that day, Asia/Shanghai',
    last_event_time  TIMESTAMP COMMENT 'last event time on that day, Asia/Shanghai'
)
COMMENT 'DWS: per-user daily behaviour summary from dwd_user_behavior_di'
PARTITIONED BY (dt STRING COMMENT 'event date yyyy-MM-dd, Asia/Shanghai')
STORED AS PARQUET