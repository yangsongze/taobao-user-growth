-- ads_user_view_df: one row per user in ads_user_tag_df on D (same population as ads_model_sample).
-- Window: the 7 days D-6 .. D. Every input uses events up to the end of D only (the label is D + 1).
INSERT OVERWRITE TABLE ads_user_view_df PARTITION (dt = '${D}')
WITH ev AS (                                  -- item-level events in the window
    SELECT user_id, item_id, category_id, behavior_type, time_stamp, event_time, dt
    FROM dwd_user_behavior_di
    WHERE dt BETWEEN date_sub('${D}', 6) AND '${D}'
),

-- ---------- item statistics (all users) ----------
item_stats AS (                               -- distinct viewers / buyers per item over the whole window
    SELECT item_id,
           COUNT(DISTINCT CASE WHEN behavior_type = 'pv'  THEN user_id END) AS pv_users,
           COUNT(DISTINCT CASE WHEN behavior_type = 'buy' THEN user_id END) AS buy_users
    FROM ev
    GROUP BY item_id
),
item_prior AS (
    SELECT SUM(buy_users) / SUM(pv_users) AS p0 FROM item_stats
),
item_conv AS (                                -- smoothed toward p0 with weight 20, capped at 1
    SELECT s.item_id,
           LEAST((s.buy_users + 20 * pr.p0) / (s.pv_users + 20), 1) AS item_conv,
           LN(1 + s.pv_users)                                       AS item_pop
    FROM item_stats s
    CROSS JOIN item_prior pr
),

-- ---------- category statistics (all users), from DWS: exact distinct users over 7 days ----------
cate_stats AS (
    SELECT category_id,
           COUNT(DISTINCT CASE WHEN pv_cnt  > 0 THEN user_id END) AS pv_users,
           COUNT(DISTINCT CASE WHEN buy_cnt > 0 THEN user_id END) AS buy_users
    FROM dws_user_category_1d
    WHERE dt BETWEEN date_sub('${D}', 6) AND '${D}'
    GROUP BY category_id
),
cate_prior AS (
    SELECT SUM(buy_users) / SUM(pv_users) AS p0 FROM cate_stats
),
cate_conv AS (
    SELECT s.category_id,
           LEAST((s.buy_users + 20 * pr.p0) / (s.pv_users + 20), 1) AS cate_conv
    FROM cate_stats s
    CROSS JOIN cate_prior pr
),

-- ---------- per user: items viewed ----------
user_item AS (                                -- user x viewed item
    SELECT user_id, item_id,
           COUNT(*)                                       AS views_7d,
           SUM(CASE WHEN dt = '${D}' THEN 1 ELSE 0 END)   AS views_d,
           MAX(time_stamp)                                AS last_view_ts
    FROM ev
    WHERE behavior_type = 'pv'
    GROUP BY user_id, item_id
),
item_feats AS (
    SELECT u.user_id,
           AVG(ic.item_conv)                                       AS view_item_conv_avg,
           MAX(ic.item_conv)                                       AS view_item_conv_max,
           MAX_BY(ic.item_conv, STRUCT(u.last_view_ts, u.item_id)) AS last_view_item_conv,   -- ties broken by item_id
           AVG(ic.item_pop)                                        AS view_item_popularity,
           MAX(u.views_7d)                                         AS max_views_one_item,
           SUM(CASE WHEN u.views_d >= 2 THEN 1 ELSE 0 END)         AS repeat_view_items_d
    FROM user_item u
    JOIN item_conv ic ON ic.item_id = u.item_id
    GROUP BY u.user_id
),

-- ---------- per user: categories viewed (DWS) ----------
user_cate AS (                                -- user x viewed category
    SELECT user_id, category_id,
           SUM(pv_cnt)                                          AS pv_7d,
           SUM(CASE WHEN dt = '${D}' THEN pv_cnt ELSE 0 END)    AS pv_d
    FROM dws_user_category_1d
    WHERE dt BETWEEN date_sub('${D}', 6) AND '${D}' AND pv_cnt > 0
    GROUP BY user_id, category_id
),
cate_feats AS (
    SELECT uc.user_id,
           AVG(cc.cate_conv)                                    AS view_cate_conv_avg,
           MAX(uc.pv_7d) / SUM(uc.pv_7d)                        AS top_cate_share,
           SUM(CASE WHEN uc.pv_d > 0 THEN 1 ELSE 0 END)         AS distinct_cate_d
    FROM user_cate uc
    JOIN cate_conv cc ON cc.category_id = uc.category_id
    GROUP BY uc.user_id
),

-- ---------- per user: timing ----------
time_feats AS (
    SELECT user_id,
           MAX_BY(hour(event_time), time_stamp)                                     AS last_event_hour,
           SUM(CASE WHEN dt = '${D}' AND behavior_type = 'pv'
                     AND hour(event_time) BETWEEN 9 AND 11 THEN 1 ELSE 0 END)       AS morning_pv_d
    FROM ev
    GROUP BY user_id
)

SELECT
    t.user_id,
    COALESCE(i.view_item_conv_avg, 0),
    COALESCE(i.view_item_conv_max, 0),
    COALESCE(i.last_view_item_conv, 0),
    COALESCE(c.view_cate_conv_avg, 0),
    COALESCE(i.view_item_popularity, 0),
    COALESCE(i.max_views_one_item, 0),
    COALESCE(i.repeat_view_items_d, 0),
    COALESCE(c.top_cate_share, 0),
    COALESCE(c.distinct_cate_d, 0),
    COALESCE(tf.last_event_hour, -1),          -- no event in the 7 days
    COALESCE(tf.morning_pv_d, 0)
FROM ads_user_tag_df t
LEFT JOIN item_feats i  ON i.user_id  = t.user_id
LEFT JOIN cate_feats c  ON c.user_id  = t.user_id
LEFT JOIN time_feats tf ON tf.user_id = t.user_id
WHERE t.dt = '${D}'
