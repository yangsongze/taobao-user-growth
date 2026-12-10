INSERT OVERWRITE TABLE dws_user_category_1d PARTITION (dt)
SELECT 
    user_id, 
    category_id, 
    SUM(CASE WHEN behavior_type = 'pv' THEN 1 ELSE 0 END) AS pv_cnt, 
    SUM(CASE WHEN behavior_type = 'buy' THEN 1 ELSE 0 END) AS buy_cnt,
    SUM(CASE WHEN behavior_type = 'fav' THEN 1 ELSE 0 END) AS fav_cnt,
    SUM(CASE WHEN behavior_type = 'cart' THEN 1 ELSE 0 END) AS cart_cnt,
    dt
FROM dwd_user_behavior_di 
GROUP BY user_id, category_id, dt
DISTRIBUTE BY dt
SORT BY user_id, category_id
;