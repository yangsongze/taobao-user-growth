INSERT OVERWRITE TABLE ads_user_tag_df PARTITION (dt = '${D}')
WITH
activity AS (
    SELECT
        user_id,
        SUM(CASE WHEN dt >= DATE_SUB('${D}', 6) THEN 1 ELSE 0 END) AS active_days_7d,
        MAX(dt)                                                    AS last_active_dt,
        DATEDIFF('${D}', MAX(dt))                                  AS days_since_active
    FROM dws_user_behavior_1d
    WHERE dt <= '${D}'
    GROUP BY user_id
),
volume AS (
    SELECT 
        user_id,
        SUM(CASE WHEN dt >= DATE_SUB('${D}', 6) THEN pv_cnt ELSE 0 END) AS pv_cnt_7d,
        SUM(CASE WHEN dt >= DATE_SUB('${D}', 6) THEN buy_cnt ELSE 0 END) AS buy_cnt_7d,
        SUM(CASE WHEN dt >= DATE_SUB('${D}', 6) THEN fav_cnt ELSE 0 END) AS fav_cnt_7d,
        SUM(CASE WHEN dt >= DATE_SUB('${D}', 6) THEN cart_cnt ELSE 0 END) AS cart_cnt_7d
    FROM dws_user_behavior_1d
    WHERE dt <= '${D}'
    GROUP BY user_id
),
prior AS (
    SELECT
        SUM(cart_cnt) / SUM(pv_cnt) AS p0_cart,     -- prior for cart_rate_7d
        SUM(buy_cnt)  / SUM(pv_cnt) AS p0_buy       -- prior for buy_rate_7d
    FROM dws_user_behavior_1d
    WHERE dt BETWEEN date_sub('${D}', 6) AND '${D}'
),
conversion AS (
    SELECT
        v.user_id,
        CAST(CASE WHEN v.pv_cnt_7d = 0 THEN NULL
                ELSE LEAST((v.cart_cnt_7d + 10 * pr.p0_cart) / (v.pv_cnt_7d + 10), 1.0)
             END AS DOUBLE) AS cart_rate_7d,
        CAST(CASE WHEN v.pv_cnt_7d = 0 THEN NULL
                ELSE LEAST((v.buy_cnt_7d  + 10 * pr.p0_buy)  / (v.pv_cnt_7d + 10), 1.0)
             END AS DOUBLE) AS buy_rate_7d
    FROM volume v
    CROSS JOIN prior pr
),
abnormal AS (
    SELECT
        v.user_id,
        CASE WHEN v.pv_cnt_7d > 0
              AND (v.cart_cnt_7d + 10 * pr.p0_cart) / (v.pv_cnt_7d + 10) > 1 THEN 1 ELSE 0 END AS abnormal_carter,
        CASE WHEN v.pv_cnt_7d > 0
              AND (v.buy_cnt_7d  + 10 * pr.p0_buy)  / (v.pv_cnt_7d + 10) > 1 THEN 1 ELSE 0 END AS abnormal_buyer
    FROM volume v
    CROSS JOIN prior pr
),
rf AS (
    SELECT
        user_id,
        DATEDIFF('${D}', MAX(dt)) AS r_days_since_buy,
        COUNT(*)                 AS f_buy_days
    FROM dws_user_behavior_1d
    WHERE dt <= '${D}' AND buy_cnt>0
    GROUP BY user_id
),
m AS (
    SELECT
        user_id,
        COUNT(DISTINCT category_id) AS m_buy_cate_cnt
    FROM dws_user_category_1d
    WHERE dt <= '${D}' AND buy_cnt>0
    GROUP BY user_id
),
rfm AS (
    SELECT *,
        concat(r_score, f_score, m_score) AS rfm_score
    FROM (
        SELECT rf.user_id, rf.r_days_since_buy, rf.f_buy_days, m.m_buy_cate_cnt,
            CASE WHEN r_days_since_buy = 0 THEN 5
            WHEN r_days_since_buy = 1      THEN 4
            WHEN r_days_since_buy <= 3     THEN 3
            WHEN r_days_since_buy <= 5     THEN 2
            ELSE 1 END                     AS r_score,
            
            CASE WHEN f_buy_days >= 5      THEN 5
            WHEN f_buy_days = 4            THEN 4
            WHEN f_buy_days = 3            THEN 3
            WHEN f_buy_days = 2            THEN 2
            ELSE 1 END                     AS f_score,
            
            CASE WHEN m_buy_cate_cnt >= 6 THEN 5
            WHEN m_buy_cate_cnt >= 4      THEN 4
            WHEN m_buy_cate_cnt  = 3      THEN 3
            WHEN m_buy_cate_cnt  = 2      THEN 2
            ELSE 1 END                    AS m_score
            
        FROM rf 
        JOIN m ON m.user_id = rf.user_id
    ) t
),
lifecycle AS (
    SELECT 
        user_id,
        CASE WHEN days_since_active <= 1      THEN 'active'
        WHEN days_since_active <=3            THEN 'cooling'
        ELSE 'dormant' END                    AS lifecycle_stage
    FROM activity
),
cat_7d AS (
    SELECT
        user_id, category_id,
        SUM(pv_cnt)  AS pv_7d,
        SUM(buy_cnt) AS buy_7d
    FROM dws_user_category_1d
    WHERE dt BETWEEN DATE_SUB('${D}', 6) AND '${D}'
    GROUP BY user_id, category_id
),
ranked AS (
    SELECT user_id, category_id,
        row_number() OVER (PARTITION BY user_id
                            ORDER BY pv_7d DESC, buy_7d DESC, category_id ASC) AS ranking
    FROM cat_7d
    WHERE pv_7d > 0
),
preference AS (
    SELECT user_id, category_id AS fav_category_id
    FROM ranked
    WHERE ranking = 1
),
params AS ( -- finally, we should check whether the time window is complete or not
    SELECT COUNT(DISTINCT dt) = 7 AS window_complete
    FROM dws_user_behavior_1d
    WHERE dt BETWEEN DATE_SUB('${D}', 6) AND '${D}'
)
SELECT
    a.user_id,
    CASE WHEN pm.window_complete THEN a.active_days_7d END AS active_days_7d,
    a.last_active_dt, 
    a.days_since_active,
    CASE WHEN pm.window_complete THEN v.pv_cnt_7d END AS pv_cnt_7d,
    CASE WHEN pm.window_complete THEN v.cart_cnt_7d END AS cart_cnt_7d,
    CASE WHEN pm.window_complete THEN v.fav_cnt_7d END AS fav_cnt_7d,
    CASE WHEN pm.window_complete THEN v.buy_cnt_7d END AS buy_cnt_7d,
    CASE WHEN pm.window_complete THEN c.cart_rate_7d END AS cart_rate_7d,
    CASE WHEN pm.window_complete THEN c.buy_rate_7d END AS buy_rate_7d,
    CASE WHEN pm.window_complete THEN ab.abnormal_carter END AS abnormal_carter,
    CASE WHEN pm.window_complete THEN ab.abnormal_buyer END AS abnormal_buyer,
    CASE WHEN r.user_id IS NOT NULL THEN 1 ELSE 0 END AS is_buyer,
    r.r_days_since_buy, r.f_buy_days, r.m_buy_cate_cnt, r.rfm_score,
    l.lifecycle_stage,
    CASE WHEN pm.window_complete THEN p.fav_category_id END AS fav_category_id,
    pm.window_complete
FROM activity a
CROSS JOIN params pm
LEFT JOIN volume     v  ON v.user_id  = a.user_id
LEFT JOIN conversion c  ON c.user_id  = a.user_id
LEFT JOIN abnormal   ab ON ab.user_id = a.user_id
LEFT JOIN rfm        r  ON r.user_id  = a.user_id
LEFT JOIN lifecycle  l  ON l.user_id  = a.user_id
LEFT JOIN preference p  ON p.user_id  = a.user_id