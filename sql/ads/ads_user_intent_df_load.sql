-- ads_user_intent_df: one row per user in ads_user_tag_df on D.
-- Every input uses events up to the end of D only (the label is D + 1).
INSERT OVERWRITE TABLE ads_user_intent_df PARTITION (dt = '${D}')
WITH ev AS (                       -- item-level events in the 7-day window ending on D
    SELECT user_id, item_id, behavior_type, time_stamp, event_time, dt
    FROM dwd_user_behavior_di
    WHERE dt BETWEEN date_sub('${D}', 6) AND '${D}'
),
params AS (                        -- end of D (midnight before D + 1), Unix seconds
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
           (p.cutoff - MAX(e.time_stamp)) / 3600                                         AS hours_since_last_event,
           (p.cutoff - MAX(CASE WHEN e.behavior_type = 'cart' THEN e.time_stamp END)) / 3600 AS hours_since_last_cart,
           SUM(CASE WHEN e.dt = '${D}' AND hour(e.event_time) >= 20
                     AND e.behavior_type = 'pv'   THEN 1 ELSE 0 END)                     AS evening_pv_d,
           SUM(CASE WHEN e.dt = '${D}' AND hour(e.event_time) >= 20
                     AND e.behavior_type = 'cart' THEN 1 ELSE 0 END)                     AS evening_cart_d
    FROM ev e
    CROSS JOIN params p
    GROUP BY e.user_id, p.cutoff
),
item_stats AS (                    -- users who viewed / bought each item, up to D
    SELECT item_id,
           COUNT(DISTINCT CASE WHEN behavior_type = 'pv'  THEN user_id END) AS pv_users,
           COUNT(DISTINCT CASE WHEN behavior_type = 'buy' THEN user_id END) AS buy_users
    FROM ev
    GROUP BY item_id
),
item_prior AS (
    SELECT SUM(buy_users) / SUM(pv_users) AS p0
    FROM item_stats
),
item_conv AS (                     -- smoothed toward p0 with weight 20, capped at 1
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
    t.user_id,
    COALESCE(o.open_cart_cnt, 0),
    COALESCE(o.open_fav_cnt, 0),
    COALESCE(o.open_cart_revisit, 0),
    COALESCE(r.hours_since_last_event, 168),   -- no event in the 7 days: at least 168 h
    COALESCE(r.hours_since_last_cart, 168),    -- no cart in the 7 days
    COALESCE(r.evening_pv_d, 0),
    COALESCE(r.evening_cart_d, 0),
    COALESCE(c.cart_item_conv_avg, 0),
    COALESCE(c.cart_item_conv_max, 0)
FROM ads_user_tag_df t
LEFT JOIN open_items o ON o.user_id = t.user_id
LEFT JOIN recency r    ON r.user_id = t.user_id
LEFT JOIN cart_conv c  ON c.user_id = t.user_id
WHERE t.dt = '${D}'
