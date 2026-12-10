-- 1. Distinct items can never exceed events - must return 0 rows
SELECT COUNT(*) FROM dws_user_behavior_1d
WHERE pv_item_cnt > pv_cnt OR item_cnt > pv_cnt + buy_cnt + fav_cnt + cart_cnt
;
-- 2. Distinct counts must sometimes be smaller than event counts
--    (if this is 0, the DISTINCT is missing)
SELECT COUNT(*) FROM dws_user_behavior_1d WHERE pv_item_cnt < pv_cnt
;
-- 3. Spot-check one user-day against DWD by hand
SELECT COUNT(*), COUNT(DISTINCT item_id) FROM dwd_user_behavior_di
WHERE user_id = 2264 AND dt = '2017-12-02' AND behavior_type = 'pv'
;