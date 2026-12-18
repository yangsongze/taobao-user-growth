CREATE TABLE IF NOT EXISTS ads_model_sample_3d (
    user_id                 BIGINT,
    -- 3-day activity, volume, conversion and habit (window: D-2 .. D)
    active_days_3d          BIGINT  COMMENT 'days with >= 1 event in the 3 days ending on D',
    pv_cnt_3d               BIGINT,
    cart_cnt_3d             BIGINT,
    fav_cnt_3d              BIGINT,
    buy_cnt_3d              BIGINT,
    cart_rate_3d            DOUBLE  COMMENT 'smoothed carts / views (k=10, 3-day pooled prior), capped at 1; 0 if no views',
    buy_rate_3d             DOUBLE  COMMENT 'smoothed buys / views, same rule; 0 if no views',
    buy_days_3d             BIGINT  COMMENT 'days with >= 1 purchase in the 3 days',
    buy_cate_cnt_3d         BIGINT  COMMENT 'distinct categories bought in the 3 days',
    -- daily lags (12): lagk = day D-(k-1)
    pv_lag1 BIGINT, pv_lag2 BIGINT, pv_lag3 BIGINT,
    cart_lag1 BIGINT, cart_lag2 BIGINT, cart_lag3 BIGINT,
    fav_lag1 BIGINT, fav_lag2 BIGINT, fav_lag3 BIGINT,
    buy_lag1 BIGINT, buy_lag2 BIGINT, buy_lag3 BIGINT,
    -- purchase intent (9), 3-day window
    open_cart_cnt           BIGINT,
    open_fav_cnt            BIGINT,
    open_cart_revisit       BIGINT,
    hours_since_last_event  DOUBLE  COMMENT 'hours to the end of D; 72 if no event in the 3 days',
    hours_since_last_cart   DOUBLE  COMMENT 'hours to the end of D; 72 if no cart in the 3 days',
    evening_pv_d            BIGINT,
    evening_cart_d          BIGINT,
    cart_item_conv_avg      DOUBLE,
    cart_item_conv_max      DOUBLE,
    -- target
    label                   INT     COMMENT '1 if the user buys on D + 1'
)
COMMENT 'ADS: model sample with 3-day window features, so that more snapshot dates have a complete window (from D = 2017-11-27)'
PARTITIONED BY (dt STRING COMMENT 'snapshot date D')
STORED AS PARQUET
