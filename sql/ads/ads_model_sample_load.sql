INSERT OVERWRITE TABLE ads_model_sample PARTITION (dt = '${D}')
WITH lags AS (
    SELECT
        user_id,
        SUM(CASE WHEN dt = '${D}'              THEN pv_cnt ELSE 0 END) AS pv_lag1,
        SUM(CASE WHEN dt = date_sub('${D}', 1) THEN pv_cnt ELSE 0 END) AS pv_lag2,
        SUM(CASE WHEN dt = date_sub('${D}', 2) THEN pv_cnt ELSE 0 END) AS pv_lag3,
        SUM(CASE WHEN dt = date_sub('${D}', 3) THEN pv_cnt ELSE 0 END) AS pv_lag4,
        SUM(CASE WHEN dt = date_sub('${D}', 4) THEN pv_cnt ELSE 0 END) AS pv_lag5,
        SUM(CASE WHEN dt = date_sub('${D}', 5) THEN pv_cnt ELSE 0 END) AS pv_lag6,
        SUM(CASE WHEN dt = date_sub('${D}', 6) THEN pv_cnt ELSE 0 END) AS pv_lag7,
        SUM(CASE WHEN dt = '${D}'              THEN cart_cnt ELSE 0 END) AS cart_lag1,
        SUM(CASE WHEN dt = date_sub('${D}', 1) THEN cart_cnt ELSE 0 END) AS cart_lag2,
        SUM(CASE WHEN dt = date_sub('${D}', 2) THEN cart_cnt ELSE 0 END) AS cart_lag3,
        SUM(CASE WHEN dt = date_sub('${D}', 3) THEN cart_cnt ELSE 0 END) AS cart_lag4,
        SUM(CASE WHEN dt = date_sub('${D}', 4) THEN cart_cnt ELSE 0 END) AS cart_lag5,
        SUM(CASE WHEN dt = date_sub('${D}', 5) THEN cart_cnt ELSE 0 END) AS cart_lag6,
        SUM(CASE WHEN dt = date_sub('${D}', 6) THEN cart_cnt ELSE 0 END) AS cart_lag7,
        SUM(CASE WHEN dt = '${D}'              THEN fav_cnt ELSE 0 END) AS fav_lag1,
        SUM(CASE WHEN dt = date_sub('${D}', 1) THEN fav_cnt ELSE 0 END) AS fav_lag2,
        SUM(CASE WHEN dt = date_sub('${D}', 2) THEN fav_cnt ELSE 0 END) AS fav_lag3,
        SUM(CASE WHEN dt = date_sub('${D}', 3) THEN fav_cnt ELSE 0 END) AS fav_lag4,
        SUM(CASE WHEN dt = date_sub('${D}', 4) THEN fav_cnt ELSE 0 END) AS fav_lag5,
        SUM(CASE WHEN dt = date_sub('${D}', 5) THEN fav_cnt ELSE 0 END) AS fav_lag6,
        SUM(CASE WHEN dt = date_sub('${D}', 6) THEN fav_cnt ELSE 0 END) AS fav_lag7,
        SUM(CASE WHEN dt = '${D}'              THEN buy_cnt ELSE 0 END) AS buy_lag1,
        SUM(CASE WHEN dt = date_sub('${D}', 1) THEN buy_cnt ELSE 0 END) AS buy_lag2,
        SUM(CASE WHEN dt = date_sub('${D}', 2) THEN buy_cnt ELSE 0 END) AS buy_lag3,
        SUM(CASE WHEN dt = date_sub('${D}', 3) THEN buy_cnt ELSE 0 END) AS buy_lag4,
        SUM(CASE WHEN dt = date_sub('${D}', 4) THEN buy_cnt ELSE 0 END) AS buy_lag5,
        SUM(CASE WHEN dt = date_sub('${D}', 5) THEN buy_cnt ELSE 0 END) AS buy_lag6,
        SUM(CASE WHEN dt = date_sub('${D}', 6) THEN buy_cnt ELSE 0 END) AS buy_lag7
    FROM dws_user_behavior_1d
    WHERE dt BETWEEN date_sub('${D}', 6) AND '${D}'
    GROUP BY user_id
)
SELECT
    t.user_id,
    t.active_days_7d, t.days_since_active,
    t.pv_cnt_7d, t.cart_cnt_7d, t.fav_cnt_7d, t.buy_cnt_7d,
    t.cart_rate_7d, t.buy_rate_7d,
    t.abnormal_carter, t.abnormal_buyer,
    t.is_buyer,
    COALESCE(t.r_days_since_buy, 99) AS r_days_since_buy,
    COALESCE(t.f_buy_days, 0)        AS f_buy_days,
    COALESCE(t.m_buy_cate_cnt, 0)    AS m_buy_cate_cnt,
    COALESCE(l.pv_lag1, 0),   COALESCE(l.pv_lag2, 0),   COALESCE(l.pv_lag3, 0),   COALESCE(l.pv_lag4, 0),
    COALESCE(l.pv_lag5, 0),   COALESCE(l.pv_lag6, 0),   COALESCE(l.pv_lag7, 0),
    COALESCE(l.cart_lag1, 0), COALESCE(l.cart_lag2, 0), COALESCE(l.cart_lag3, 0), COALESCE(l.cart_lag4, 0),
    COALESCE(l.cart_lag5, 0), COALESCE(l.cart_lag6, 0), COALESCE(l.cart_lag7, 0),
    COALESCE(l.fav_lag1, 0),  COALESCE(l.fav_lag2, 0),  COALESCE(l.fav_lag3, 0),  COALESCE(l.fav_lag4, 0),
    COALESCE(l.fav_lag5, 0),  COALESCE(l.fav_lag6, 0),  COALESCE(l.fav_lag7, 0),
    COALESCE(l.buy_lag1, 0),  COALESCE(l.buy_lag2, 0),  COALESCE(l.buy_lag3, 0),  COALESCE(l.buy_lag4, 0),
    COALESCE(l.buy_lag5, 0),  COALESCE(l.buy_lag6, 0),  COALESCE(l.buy_lag7, 0),
    CASE WHEN nxt.buy_cnt > 0 THEN 1 ELSE 0 END AS label
FROM ads_user_tag_df t
LEFT JOIN lags l                   ON l.user_id   = t.user_id
LEFT JOIN dws_user_behavior_1d nxt ON nxt.user_id = t.user_id
                                  AND nxt.dt      = date_add('${D}', 1)
WHERE t.dt = '${D}'