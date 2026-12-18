CREATE TABLE IF NOT EXISTS ads_user_score_df (
    user_id       BIGINT  COMMENT 'user ID',
    score         DOUBLE  COMMENT 'predicted probability of buying on D + 1 (production model)',
    rule_score    DOUBLE  COMMENT 'benchmark rule: carts + buys on D',
    model_version STRING  COMMENT 'version of the model that produced the score (models/production/manifest.json)'
)
COMMENT 'ADS: daily purchase-propensity scores per user, one partition per snapshot date D'
PARTITIONED BY (dt STRING COMMENT 'snapshot date D, yyyy-MM-dd')
STORED AS PARQUET
