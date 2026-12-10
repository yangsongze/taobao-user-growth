INSERT OVERWRITE TABLE dws_user_behavior_1d PARTITION (dt)
SELECT
    user_id,
    SUM(CASE WHEN behavior_type = 'pv' THEN 1 ELSE 0 END) AS pv_cnt,
    SUM(CASE WHEN behavior_type = 'buy' THEN 1 ELSE 0 END) AS buy_cnt,
    SUM(CASE WHEN behavior_type = 'fav' THEN 1 ELSE 0 END) AS fav_cnt,
    SUM(CASE WHEN behavior_type = 'cart' THEN 1 ELSE 0 END) AS cart_cnt,
    COUNT(DISTINCT CASE WHEN behavior_type = 'pv' THEN item_id ELSE NULL END) AS pv_item_cnt,
    COUNT(DISTINCT CASE WHEN behavior_type = 'buy' THEN item_id ELSE NULL END) AS buy_item_cnt,
    COUNT(DISTINCT CASE WHEN behavior_type = 'fav' THEN item_id ELSE NULL END) AS fav_item_cnt,
    COUNT(DISTINCT CASE WHEN behavior_type = 'cart' THEN item_id ELSE NULL END) AS cart_item_cnt,
    COUNT(DISTINCT CASE WHEN behavior_type = 'pv' THEN category_id ELSE NULL END) AS pv_cate_cnt,
    COUNT(DISTINCT CASE WHEN behavior_type = 'buy' THEN category_id ELSE NULL END) AS buy_cate_cnt,
    COUNT(DISTINCT CASE WHEN behavior_type = 'fav' THEN category_id ELSE NULL END) AS fav_cate_cnt,
    COUNT(DISTINCT CASE WHEN behavior_type = 'cart' THEN category_id ELSE NULL END) AS cart_cate_cnt,
    COUNT(DISTINCT item_id) AS item_cnt,
    COUNT(DISTINCT category_id) AS cate_cnt,
    MIN(event_time) AS first_event_time,
    MAX(event_time) AS last_event_time,
    dt
FROM dwd_user_behavior_di
GROUP BY user_id, dt
DISTRIBUTE BY dt
SORT BY user_id
;