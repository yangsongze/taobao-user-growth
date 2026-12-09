SET hive.exec.dynamic.partition.mode=nonstrict;
SET TIME ZONE 'Asia/Shanghai';
INSERT OVERWRITE TABLE dwd_user_behavior_di PARTITION (dt)
SELECT DISTINCT
    user_id,
    item_id,
    category_id,
    behavior_type,
    time_stamp,
    timestamp_seconds(time_stamp) AS event_time,
    from_unixtime(time_stamp, 'yyyy-MM-dd') AS dt
FROM ods_user_behavior
WHERE time_stamp >= unix_timestamp('2017-11-25 00:00:00')  -- 2017-11-25 00:00 Asia/Shanghai
    AND time_stamp < unix_timestamp('2017-12-04 00:00:00') -- 2017-12-04 00:00 Asia/Shanghai
DISTRIBUTE BY dt
SORT BY user_id, time_stamp
;