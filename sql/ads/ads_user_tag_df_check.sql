SELECT COUNT(*) AS total_rows, COUNT(DISTINCT user_id) AS distinct_users,
       SUM(is_buyer) AS buyers,
       SUM(CASE WHEN fav_category_id IS NULL THEN 1 ELSE 0 END) AS null_fav_category,
       SUM(CASE WHEN is_buyer = 0 AND rfm_score IS NOT NULL THEN 1 ELSE 0 END) AS nonbuyer_with_rfm,
       SUM(CASE WHEN cart_rate_7d > 1 OR buy_rate_7d > 1 THEN 1 ELSE 0 END) AS rates_over_1,
       SUM(abnormal_carter) AS abnormal_carters, SUM(abnormal_buyer) AS abnormal_buyers,
       MAX(CAST(window_complete AS INT))                         AS window_complete,       -- 0 for 25–30 Nov, 1 from 1 Dec
       SUM(CASE WHEN active_days_7d IS NULL THEN 1 ELSE 0 END)   AS null_7d_tags
FROM ads_user_tag_df
WHERE dt = '${D}'