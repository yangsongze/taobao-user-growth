CREATE TABLE IF NOT EXISTS ads_user_view_df (
    user_id                BIGINT  COMMENT 'user ID',
    -- how buyable are the items / categories the user viewed (7 days ending on D)
    view_item_conv_avg     DOUBLE  COMMENT 'mean smoothed buy rate (buyers / viewers, all users) of distinct items viewed; 0 if no views',
    view_item_conv_max     DOUBLE  COMMENT 'max smoothed buy rate of distinct items viewed; 0 if no views',
    last_view_item_conv    DOUBLE  COMMENT 'smoothed buy rate of the most recently viewed item; 0 if no views',
    view_cate_conv_avg     DOUBLE  COMMENT 'mean smoothed buy rate of categories viewed; 0 if no views',
    view_item_popularity   DOUBLE  COMMENT 'mean ln(1 + distinct viewers) of items viewed; 0 if no views',
    -- focus and repeat viewing
    max_views_one_item     BIGINT  COMMENT 'most views of a single item in the 7 days',
    repeat_view_items_d    BIGINT  COMMENT 'items viewed 2+ times on D',
    top_cate_share         DOUBLE  COMMENT 'share of 7-day views in the most-viewed category; 0 if no views',
    distinct_cate_d        BIGINT  COMMENT 'distinct categories viewed on D',
    -- timing
    last_event_hour        INT     COMMENT 'hour (0-23, Asia/Shanghai) of the last event in the 7 days; -1 if none',
    morning_pv_d           BIGINT  COMMENT 'views on D between 09:00 and 11:59'
)
COMMENT 'ADS: what each user viewed and when, per snapshot date D, from DWD events and DWS category summaries up to the end of D'
PARTITIONED BY (dt STRING COMMENT 'snapshot date D, yyyy-MM-dd')
STORED AS PARQUET
