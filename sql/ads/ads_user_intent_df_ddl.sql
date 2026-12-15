CREATE TABLE IF NOT EXISTS ads_user_intent_df (
    user_id                 BIGINT  COMMENT 'user ID',
    open_cart_cnt           BIGINT  COMMENT 'items carted in the 7 days to D with no purchase at or after the last cart',
    open_fav_cnt            BIGINT  COMMENT 'items favourited in the 7 days to D with no purchase at or after the last fav',
    open_cart_revisit       BIGINT  COMMENT 'open-cart items viewed again on D',
    hours_since_last_event  DOUBLE  COMMENT 'hours from the last event (7d window) to the end of D; 168 if none',
    hours_since_last_cart   DOUBLE  COMMENT 'hours from the last cart (7d window) to the end of D; 168 if none',
    evening_pv_d            BIGINT  COMMENT 'views on D from 20:00 (Asia/Shanghai)',
    evening_cart_d          BIGINT  COMMENT 'carts on D from 20:00 (Asia/Shanghai)',
    cart_item_conv_avg      DOUBLE  COMMENT 'mean smoothed buy rate (buy users / view users, up to D) of items carted in 7d; 0 if none',
    cart_item_conv_max      DOUBLE  COMMENT 'max smoothed buy rate of items carted in 7d; 0 if none'
)
COMMENT 'ADS: purchase-intent features per user and snapshot date D, built from DWD item-level events up to the end of D'
PARTITIONED BY (dt STRING COMMENT 'snapshot date D, yyyy-MM-dd')
STORED AS PARQUET
