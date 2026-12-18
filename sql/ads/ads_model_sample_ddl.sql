CREATE TABLE IF NOT EXISTS ads_model_sample (
    user_id            BIGINT,
    -- ADS tag features (14)
    active_days_7d     INT,
    days_since_active  INT,
    pv_cnt_7d          BIGINT,
    cart_cnt_7d        BIGINT,
    fav_cnt_7d         BIGINT,
    buy_cnt_7d         BIGINT,
    cart_rate_7d       DOUBLE,
    buy_rate_7d        DOUBLE,
    abnormal_carter    INT,
    abnormal_buyer     INT,
    is_buyer           INT,
    r_days_since_buy   INT,
    f_buy_days         BIGINT,
    m_buy_cate_cnt     BIGINT,
    -- daily lags (28): lagk = day D-(k-1)
    pv_lag1 BIGINT, pv_lag2 BIGINT, pv_lag3 BIGINT, pv_lag4 BIGINT,
    pv_lag5 BIGINT, pv_lag6 BIGINT, pv_lag7 BIGINT,
    cart_lag1 BIGINT, cart_lag2 BIGINT, cart_lag3 BIGINT, cart_lag4 BIGINT,
    cart_lag5 BIGINT, cart_lag6 BIGINT, cart_lag7 BIGINT,
    fav_lag1 BIGINT, fav_lag2 BIGINT, fav_lag3 BIGINT, fav_lag4 BIGINT,
    fav_lag5 BIGINT, fav_lag6 BIGINT, fav_lag7 BIGINT,
    buy_lag1 BIGINT, buy_lag2 BIGINT, buy_lag3 BIGINT, buy_lag4 BIGINT,
    buy_lag5 BIGINT, buy_lag6 BIGINT, buy_lag7 BIGINT,
    -- target: bought on D+1
    label              INT
)
PARTITIONED BY (dt STRING)
STORED AS PARQUET;