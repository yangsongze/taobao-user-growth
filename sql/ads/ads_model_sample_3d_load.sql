-- ads_model_sample_3d: one row per user seen up to D (same population as ads_model_sample).
-- Every feature uses the 3 days D-2 .. D only, so a row means the same thing on every D.
-- The label uses D + 1.
INSERT OVERWRITE TABLE ads_model_sample_3d PARTITION (dt = '${D}')
WITH pop AS (                      -- everyone seen up to D
    SELECT user_id FROM ads_user_tag_df WHERE dt = '${D}'
),
day AS (                           -- daily summaries in the window (a row exists only on active days)
    SELECT user_id, dt, pv_cnt, cart_cnt, fav_cnt, buy_cnt
    FROM dws_user_behavior_1d
    WHERE dt BETWEEN date_sub('${D}', 2) AND '${D}'
),
agg AS (
    SELECT user_id,
           COUNT(*)                                            AS active_days_3d,
           SUM(pv_cnt) AS pv_cnt_3d, SUM(cart_cnt) AS cart_cnt_3d,
           SUM(fav_cnt) AS fav_cnt_3d, SUM(buy_cnt) AS buy_cnt_3d,
           SUM(CASE WHEN buy_cnt > 0 THEN 1 ELSE 0 END)        AS buy_days_3d,
           SUM(CASE WHEN dt = '${D}'              THEN pv_cnt   ELSE 0 END) AS pv_lag1,
           SUM(CASE WHEN dt = date_sub('${D}', 1) THEN pv_cnt   ELSE 0 END) AS pv_lag2,
           SUM(CASE WHEN dt = date_sub('${D}', 2) THEN pv_cnt   ELSE 0 END) AS pv_lag3,
           SUM(CASE WHEN dt = '${D}'              THEN cart_cnt ELSE 0 END) AS cart_lag1,
           SUM(CASE WHEN dt = date_sub('${D}', 1) THEN cart_cnt ELSE 0 END) AS cart_lag2,
           SUM(CASE WHEN dt = date_sub('${D}', 2) THEN cart_cnt ELSE 0 END) AS cart_lag3,
           SUM(CASE WHEN dt = '${D}'              THEN fav_cnt  ELSE 0 END) AS fav_lag1,
           SUM(CASE WHEN dt = date_sub('${D}', 1) THEN fav_cnt  ELSE 0 END) AS fav_lag2,
           SUM(CASE WHEN dt = date_sub('${D}', 2) THEN fav_cnt  ELSE 0 END) AS fav_lag3,
           SUM(CASE WHEN dt = '${D}'              THEN buy_cnt  ELSE 0 END) AS buy_lag1,
           SUM(CASE WHEN dt = date_sub('${D}', 1) THEN buy_cnt  ELSE 0 END) AS buy_lag2,
           SUM(CASE WHEN dt = date_sub('${D}', 2) THEN buy_cnt  ELSE 0 END) AS buy_lag3
    FROM day
    GROUP BY user_id
),
prior AS (
    SELECT SUM(cart_cnt) / SUM(pv_cnt) AS p0_cart,
           SUM(buy_cnt)  / SUM(pv_cnt) AS p0_buy
    FROM day
),
rates AS (
    SELECT a.user_id,
           CASE WHEN a.pv_cnt_3d = 0 THEN 0
                ELSE LEAST((a.cart_cnt_3d + 10 * pr.p0_cart) / (a.pv_cnt_3d + 10), 1) END AS cart_rate_3d,
           CASE WHEN a.pv_cnt_3d = 0 THEN 0
                ELSE LEAST((a.buy_cnt_3d  + 10 * pr.p0_buy)  / (a.pv_cnt_3d + 10), 1) END AS buy_rate_3d
    FROM agg a
    CROSS JOIN prior pr
),
bcat AS (
    SELECT user_id, COUNT(DISTINCT category_id) AS buy_cate_cnt_3d
    FROM dws_user_category_1d
    WHERE dt BETWEEN date_sub('${D}', 2) AND '${D}' AND buy_cnt > 0
    GROUP BY user_id
),
ev AS (                            -- item-level events in the window
    SELECT user_id, item_id, behavior_type, time_stamp, event_time, dt
    FROM dwd_user_behavior_di
    WHERE dt BETWEEN date_sub('${D}', 2) AND '${D}'
),
params AS (                        -- end of D, Unix seconds
    SELECT unix_timestamp(CAST(date_add('${D}', 1) AS TIMESTAMP)) AS cutoff
),
ui AS (                            -- user x item: last time of each behaviour
    SELECT user_id, item_id,
           MAX(CASE WHEN behavior_type = 'cart' THEN time_stamp END) AS last_cart,
           MAX(CASE WHEN behavior_type = 'fav'  THEN time_stamp END) AS last_fav,
           MAX(CASE WHEN behavior_type = 'buy'  THEN time_stamp END) AS last_buy,
           MAX(CASE WHEN behavior_type = 'pv' AND dt = '${D}' THEN 1 ELSE 0 END) AS viewed_on_d
    FROM ev
    GROUP BY user_id, item_id
),
open_items AS (                    -- open = no purchase at or after the last cart / fav
    SELECT user_id,
           SUM(CASE WHEN last_cart IS NOT NULL
                     AND (last_buy IS NULL OR last_buy < last_cart) THEN 1 ELSE 0 END) AS open_cart_cnt,
           SUM(CASE WHEN last_fav IS NOT NULL
                     AND (last_buy IS NULL OR last_buy < last_fav)  THEN 1 ELSE 0 END) AS open_fav_cnt,
           SUM(CASE WHEN last_cart IS NOT NULL
                     AND (last_buy IS NULL OR last_buy < last_cart)
                     AND viewed_on_d = 1                            THEN 1 ELSE 0 END) AS open_cart_revisit
    FROM ui
    GROUP BY user_id
),
recency AS (
    SELECT e.user_id,
           (p.cutoff - MAX(e.time_stamp)) / 3600                                             AS hours_since_last_event,
           (p.cutoff - MAX(CASE WHEN e.behavior_type = 'cart' THEN e.time_stamp END)) / 3600 AS hours_since_last_cart,
           SUM(CASE WHEN e.dt = '${D}' AND hour(e.event_time) >= 20
                     AND e.behavior_type = 'pv'   THEN 1 ELSE 0 END)                         AS evening_pv_d,
           SUM(CASE WHEN e.dt = '${D}' AND hour(e.event_time) >= 20
                     AND e.behavior_type = 'cart' THEN 1 ELSE 0 END)                         AS evening_cart_d
    FROM ev e
    CROSS JOIN params p
    GROUP BY e.user_id, p.cutoff
),
item_stats AS (
    SELECT item_id,
           COUNT(DISTINCT CASE WHEN behavior_type = 'pv'  THEN user_id END) AS pv_users,
           COUNT(DISTINCT CASE WHEN behavior_type = 'buy' THEN user_id END) AS buy_users
    FROM ev
    GROUP BY item_id
),
item_prior AS (
    SELECT SUM(buy_users) / SUM(pv_users) AS p0 FROM item_stats
),
item_conv AS (
    SELECT s.item_id,
           LEAST((s.buy_users + 20 * pr.p0) / (s.pv_users + 20), 1) AS item_conv
    FROM item_stats s
    CROSS JOIN item_prior pr
),
cart_conv AS (
    SELECT u.user_id,
           AVG(ic.item_conv) AS cart_item_conv_avg,
           MAX(ic.item_conv) AS cart_item_conv_max
    FROM ui u
    JOIN item_conv ic ON ic.item_id = u.item_id
    WHERE u.last_cart IS NOT NULL
    GROUP BY u.user_id
)
SELECT
    p.user_id,
    COALESCE(a.active_days_3d, 0),
    COALESCE(a.pv_cnt_3d, 0), COALESCE(a.cart_cnt_3d, 0), COALESCE(a.fav_cnt_3d, 0), COALESCE(a.buy_cnt_3d, 0),
    COALESCE(r.cart_rate_3d, 0), COALESCE(r.buy_rate_3d, 0),
    COALESCE(a.buy_days_3d, 0),
    COALESCE(b.buy_cate_cnt_3d, 0),
    COALESCE(a.pv_lag1, 0),   COALESCE(a.pv_lag2, 0),   COALESCE(a.pv_lag3, 0),
    COALESCE(a.cart_lag1, 0), COALESCE(a.cart_lag2, 0), COALESCE(a.cart_lag3, 0),
    COALESCE(a.fav_lag1, 0),  COALESCE(a.fav_lag2, 0),  COALESCE(a.fav_lag3, 0),
    COALESCE(a.buy_lag1, 0),  COALESCE(a.buy_lag2, 0),  COALESCE(a.buy_lag3, 0),
    COALESCE(o.open_cart_cnt, 0), COALESCE(o.open_fav_cnt, 0), COALESCE(o.open_cart_revisit, 0),
    COALESCE(rc.hours_since_last_event, 72),   -- no event in the 3 days: at least 72 h
    COALESCE(rc.hours_since_last_cart, 72),
    COALESCE(rc.evening_pv_d, 0), COALESCE(rc.evening_cart_d, 0),
    COALESCE(c.cart_item_conv_avg, 0), COALESCE(c.cart_item_conv_max, 0),
    CASE WHEN nxt.buy_cnt > 0 THEN 1 ELSE 0 END AS label
FROM pop p
LEFT JOIN agg        a  ON a.user_id  = p.user_id
LEFT JOIN rates      r  ON r.user_id  = p.user_id
LEFT JOIN bcat       b  ON b.user_id  = p.user_id
LEFT JOIN open_items o  ON o.user_id  = p.user_id
LEFT JOIN recency    rc ON rc.user_id = p.user_id
LEFT JOIN cart_conv  c  ON c.user_id  = p.user_id
LEFT JOIN dws_user_behavior_1d nxt ON nxt.user_id = p.user_id
                                  AND nxt.dt      = date_add('${D}', 1)
