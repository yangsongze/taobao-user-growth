CREATE TABLE IF NOT EXISTS ads_user_tag_df (
    user_id            BIGINT  COMMENT 'user ID',
    -- Activity
    active_days_7d     INT     COMMENT 'days with >= 1 event in the 7 days ending on dt; NULL if window_complete is FALSE',
    last_active_dt     STRING  COMMENT 'latest active date up to dt, yyyy-MM-dd; never NULL',
    days_since_active  INT     COMMENT 'datediff(dt, last_active_dt); 0 = active on dt',
    -- Volume
    pv_cnt_7d          BIGINT  COMMENT 'views in the 7 days ending on dt',
    cart_cnt_7d        BIGINT  COMMENT 'carts in the 7 days ending on dt',
    fav_cnt_7d         BIGINT  COMMENT 'favorites in the 7 days ending on dt',
    buy_cnt_7d         BIGINT  COMMENT 'purchases in the 7 days ending on dt',
    -- Conversion
    cart_rate_7d       DOUBLE  COMMENT 'smoothed carts / views (k=10, pooled prior), capped at 1; NULL if 0 views',
    buy_rate_7d        DOUBLE  COMMENT 'smoothed buys / views (k=10, pooled prior), capped at 1; NULL if 0 views',
    abnormal_carter    INT     COMMENT '1 if uncapped smoothed cart rate > 1 (carts far exceed views), else 0',
    abnormal_buyer     INT     COMMENT '1 if uncapped smoothed buy rate > 1 (buys far exceed views), else 0',
    -- RFM
    is_buyer           INT     COMMENT '1 if >= 1 purchase up to dt, else 0',
    r_days_since_buy   INT     COMMENT 'datediff(dt, last purchase date); 0 = bought on dt; NULL if never bought',
    f_buy_days         BIGINT  COMMENT 'days with >= 1 purchase up to dt; NULL if never bought',
    m_buy_cate_cnt     BIGINT  COMMENT 'distinct categories bought up to dt (proxy for M, no price data); NULL if never bought',
    rfm_score          STRING  COMMENT 'R, F, M scored 1-5 by fixed thresholds, e.g. 545; NULL if never bought',
    -- Lifecycle and preference
    lifecycle_stage    STRING  COMMENT 'active: days_since_active 0-1 / cooling: 2-3 / dormant: >= 4',
    fav_category_id    BIGINT  COMMENT 'most-viewed category in the 7 days ending on dt; tie-break: views, buys, smallest id; NULL if no views',
    -- Window Complete?
    window_complete  BOOLEAN COMMENT 'TRUE if all 7 days of the window ending on dt exist in DWS; when FALSE, every 7-day tag is NULL'
)
COMMENT 'ADS: daily snapshot of user tags; partition dt = D uses only data with dt <= D'
PARTITIONED BY (dt STRING COMMENT 'snapshot date yyyy-MM-dd, Asia/Shanghai')
STORED AS PARQUET