/* =====================================================================
   GOOGLE MERCHANDISE STORE: CONVERSION FUNNEL ANALYSIS UPDATED VERSION 12/2026
   Data:    bigquery-public-data.google_analytics_sample (GA360 sample)
   Period:  Aug 1, 2016 - Jul 31, 2017
   Project: my-project-funnel-475721.funnel_analysis

   Definitions used throughout
   - Revenue = totals.transactionRevenue (excludes tax & shipping), / 1e6 → USD
   - AOV     = total revenue / total transactions (not AVG of session revenue)
   - Funnel  = "strict": a visitor counts at a stage only if they also
               reached every earlier stage
   - Segment conversion (device, source, country) = purchase sessions / sessions
   - Session key = visitor_id + session_id + session_date
     (visitId alone is not unique; sessions crossing midnight repeat)

   eCommerceAction.action_type codes
     1 = product list click   2 = product detail view   3 = add to cart
     4 = remove from cart     5 = checkout              6 = purchase
     7 = refund               8 = checkout option       0 = unknown
   ===================================================================== */


/* =====================================================================
   0. EXPLORE THE RAW DATA
   ===================================================================== */

   -- 0a. Peek at one day of raw data
SELECT *
FROM `bigquery-public-data.google_analytics_sample.ga_sessions_20170801`
LIMIT 5;

-- 0b. Column names and types
SELECT column_name, data_type
FROM `bigquery-public-data.google_analytics_sample.INFORMATION_SCHEMA.COLUMNS`
WHERE table_name = 'ga_sessions_20170801'
ORDER BY ordinal_position;


/* =====================================================================
   1. BUILD FLATTENED TABLES
   ===================================================================== */

CREATE SCHEMA IF NOT EXISTS `my-project-funnel-475721.funnel_analysis`;

-- 1a. One row per session
CREATE OR REPLACE TABLE `my-project-funnel-475721.funnel_analysis.ga_sessions_flattened` AS
SELECT
  -- IDs
  fullVisitorId                        AS visitor_id,
  visitId                              AS session_id,
  visitNumber                          AS visit_number,
  -- Date & time
  PARSE_DATE('%Y%m%d', date)           AS session_date,
  TIMESTAMP_SECONDS(visitStartTime)    AS session_start_timestamp,
  -- Channel & traffic source
  channelGrouping                      AS channel_group,
  trafficSource.source                 AS traffic_source,
  trafficSource.medium                 AS traffic_medium,
  trafficSource.campaign               AS campaign_name,
  trafficSource.keyword                AS search_keyword,
  -- Device
  device.deviceCategory                AS device_type,
  device.browser                       AS browser,
  device.operatingSystem               AS operating_system,
  device.isMobile                      AS is_mobile,
  -- Geography
  geoNetwork.country                   AS country,
  geoNetwork.region                    AS region,
  geoNetwork.city                      AS city,
  -- Session metrics
  totals.visits                        AS total_visits,
  totals.hits                          AS total_hits,
  totals.pageviews                     AS total_pageviews,
  totals.timeOnSite                    AS time_on_site_seconds,
  totals.bounces                       AS bounces,
  totals.transactions                  AS transactions,
  totals.transactionRevenue            AS transaction_revenue_micros,
  totals.newVisits                     AS new_visits,
  socialEngagementType                 AS social_engagement_type
FROM `bigquery-public-data.google_analytics_sample.ga_sessions_*`
WHERE _TABLE_SUFFIX BETWEEN '20160801' AND '20170731';

-- 1b. One row per hit (page view / event)
CREATE OR REPLACE TABLE `my-project-funnel-475721.funnel_analysis.ga_hits_flattened` AS
SELECT
  fullVisitorId                        AS visitor_id,
  visitId                              AS session_id,
  PARSE_DATE('%Y%m%d', date)           AS session_date,
  hit.hitNumber                        AS hit_number,
  hit.type                             AS hit_type,
  hit.time                             AS hit_time_milliseconds,
  hit.isEntrance                       AS is_entrance,
  hit.isExit                           AS is_exit,
  hit.page.pagePath                    AS page_path,
  hit.page.pageTitle                   AS page_title,
  hit.eCommerceAction.action_type      AS ecommerce_action,   -- funnel step
  hit.eventInfo.eventCategory          AS event_category,
  hit.eventInfo.eventAction            AS event_action,
  hit.eventInfo.eventLabel             AS event_label,
  hit.transaction.transactionId        AS transaction_id,
  hit.transaction.transactionRevenue   AS transaction_revenue_micros
FROM `bigquery-public-data.google_analytics_sample.ga_sessions_*`,
  UNNEST(hits) AS hit
WHERE _TABLE_SUFFIX BETWEEN '20160801' AND '20170731';

-- 1c. One row per product per hit
CREATE OR REPLACE TABLE `my-project-funnel-475721.funnel_analysis.ga_products_flattened` AS
SELECT
  fullVisitorId                        AS visitor_id,
  visitId                              AS session_id,
  PARSE_DATE('%Y%m%d', date)           AS session_date,
  hit.hitNumber                        AS hit_number,
  product.productSKU                   AS product_sku,
  product.v2ProductName                AS product_name,
  product.v2ProductCategory            AS product_category,
  product.productQuantity              AS product_quantity,
  product.productRevenue               AS product_revenue_micros,
  product.isClick                      AS is_product_click,
  product.isImpression                 AS is_product_impression,
  hit.eCommerceAction.action_type      AS ecommerce_action
FROM `bigquery-public-data.google_analytics_sample.ga_sessions_*`,
  UNNEST(hits) AS hit,
  UNNEST(hit.product) AS product
WHERE _TABLE_SUFFIX BETWEEN '20160801' AND '20170731'
  AND product.productSKU IS NOT NULL;

-- 1d. One row per session with funnel flags + segments + revenue.
CREATE OR REPLACE TABLE `my-project-funnel-475721.funnel_analysis.session_funnel` AS
WITH session_steps AS (
  SELECT
    visitor_id,
    session_id,
    session_date,
    MAX(IF(ecommerce_action = '2', 1, 0)) AS viewed_product,
    MAX(IF(ecommerce_action = '3', 1, 0)) AS added_to_cart,
    MAX(IF(ecommerce_action = '5', 1, 0)) AS started_checkout,
    MAX(IF(ecommerce_action = '6', 1, 0)) AS purchased
  FROM `my-project-funnel-475721.funnel_analysis.ga_hits_flattened`
  GROUP BY visitor_id, session_id, session_date
)
SELECT
  s.visitor_id,
  s.session_id,
  s.session_date,
  s.device_type,
  s.browser,
  s.operating_system,
  s.channel_group,
  s.traffic_source,
  s.traffic_medium,
  s.country,
  st.viewed_product,
  st.added_to_cart,
  st.started_checkout,
  st.purchased,
  IFNULL(s.transactions, 0)                       AS transactions,
  IFNULL(s.transaction_revenue_micros, 0) / 1e6   AS revenue_usd
FROM `my-project-funnel-475721.funnel_analysis.ga_sessions_flattened` s
JOIN session_steps st
  USING (visitor_id, session_id, session_date);


/* =====================================================================
   2. SANITY CHECKS
   ===================================================================== */

-- 2a. How often each ecommerce action appears
SELECT
  ecommerce_action,
  COUNT(*)                   AS action_count,
  COUNT(DISTINCT visitor_id) AS unique_visitors
FROM `my-project-funnel-475721.funnel_analysis.ga_hits_flattened`
WHERE ecommerce_action IS NOT NULL
GROUP BY ecommerce_action
ORDER BY ecommerce_action;

-- 2b. Quick look at the flattened tables
SELECT * FROM `my-project-funnel-475721.funnel_analysis.ga_sessions_flattened` LIMIT 100;
SELECT * FROM `my-project-funnel-475721.funnel_analysis.ga_hits_flattened`     LIMIT 100;
SELECT * FROM `my-project-funnel-475721.funnel_analysis.ga_products_flattened` LIMIT 100;
SELECT * FROM `my-project-funnel-475721.funnel_analysis.session_funnel`        LIMIT 100;


/* =====================================================================
   3. HEADLINE KPIs
   ===================================================================== */

SELECT
  COUNT(DISTINCT visitor_id)                                    AS unique_visitors,
  COUNT(*)                                                      AS sessions,
  COUNT(DISTINCT IF(transactions > 0, visitor_id, NULL))        AS purchasing_visitors,
  SUM(transactions)                                             AS total_transactions,
  ROUND(SUM(revenue_usd), 2)                                    AS total_revenue_usd,
  ROUND(SAFE_DIVIDE(SUM(revenue_usd), SUM(transactions)), 2)    AS avg_order_value_usd,
  ROUND(SAFE_DIVIDE(COUNTIF(transactions > 0), COUNT(*)) * 100, 2)
                                                                AS session_conversion_rate_pct,
  ROUND(SAFE_DIVIDE(COUNT(DISTINCT IF(transactions > 0, visitor_id, NULL)),
                    COUNT(DISTINCT visitor_id)) * 100, 2)       AS visitor_conversion_rate_pct
FROM `my-project-funnel-475721.funnel_analysis.session_funnel`;


/* =====================================================================
   4. CONVERSION FUNNEL (visitor level)
   ===================================================================== */

WITH visitor_steps AS (
  SELECT
    visitor_id,
    MAX(viewed_product)   AS viewed,
    MAX(added_to_cart)    AS added,
    MAX(started_checkout) AS checked_out,
    MAX(purchased)        AS bought
  FROM `my-project-funnel-475721.funnel_analysis.session_funnel`
  GROUP BY visitor_id
),
stages AS (
  SELECT 1 AS stage_order, 'Total Visitors' AS stage,
         COUNT(*) AS visitors_in_order, COUNT(*) AS visitors_any_order
  FROM visitor_steps
  UNION ALL
  SELECT 2, 'Product Detail View',
         SUM(viewed), SUM(viewed)
  FROM visitor_steps
  UNION ALL
  SELECT 3, 'Add to Cart',
         SUM(viewed * added), SUM(added)
  FROM visitor_steps
  UNION ALL
  SELECT 4, 'Checkout',
         SUM(viewed * added * checked_out), SUM(checked_out)
  FROM visitor_steps
  UNION ALL
  SELECT 5, 'Purchase',
         SUM(viewed * added * checked_out * bought), SUM(bought)
  FROM visitor_steps
)
SELECT
  stage_order,
  stage,
  visitors_in_order,
  visitors_any_order,
  ROUND(SAFE_DIVIDE(visitors_in_order,
        LAG(visitors_in_order) OVER (ORDER BY stage_order)) * 100, 2)          AS pct_of_previous_stage,
  ROUND(SAFE_DIVIDE(visitors_in_order,
        FIRST_VALUE(visitors_in_order) OVER (ORDER BY stage_order)) * 100, 2)  AS pct_of_total_visitors,
  LAG(visitors_in_order) OVER (ORDER BY stage_order) - visitors_in_order       AS dropped_from_previous
FROM stages
ORDER BY stage_order;


/* =====================================================================
   5. CART ABANDONMENT & REVENUE AT RISK (visitor level)

   ===================================================================== */

WITH visitor_flags AS (
  SELECT
    visitor_id,
    MAX(added_to_cart) AS added,
    MAX(purchased)     AS bought
  FROM `my-project-funnel-475721.funnel_analysis.session_funnel`
  GROUP BY visitor_id
),
aov AS (
  SELECT SAFE_DIVIDE(SUM(revenue_usd), SUM(transactions)) AS avg_order_value
  FROM `my-project-funnel-475721.funnel_analysis.session_funnel`
  WHERE transactions > 0
)
SELECT
  COUNTIF(added = 1)                       AS cart_visitors,
  COUNTIF(added = 1 AND bought = 1)        AS cart_visitors_who_bought,
  COUNTIF(added = 1 AND bought = 0)        AS abandoned_cart_visitors,
  ROUND(SAFE_DIVIDE(COUNTIF(added = 1 AND bought = 0),
                    COUNTIF(added = 1)) * 100, 2)                          AS abandonment_rate_pct,
  ROUND(MAX(a.avg_order_value), 2)                                         AS avg_order_value_usd,
  ROUND(COUNTIF(added = 1 AND bought = 0) * MAX(a.avg_order_value), 2)     AS max_lost_revenue_usd,
  ROUND(COUNTIF(added = 1 AND bought = 0) * MAX(a.avg_order_value) * 0.10, 2)
                                                                           AS recoverable_at_10pct_usd
FROM visitor_flags
CROSS JOIN aov a;


/* =====================================================================
   6. SEGMENT BREAKDOWNS (session level)

   ===================================================================== */

-- 6a. Funnel + revenue by device
SELECT
  device_type,
  COUNT(*)                                                   AS sessions,
  COUNT(DISTINCT visitor_id)                                 AS visitors,
  SUM(viewed_product)                                        AS product_view_sessions,
  SUM(added_to_cart)                                         AS cart_sessions,
  SUM(purchased)                                             AS purchase_sessions,
  ROUND(SAFE_DIVIDE(SUM(added_to_cart), SUM(viewed_product)) * 100, 2)
                                                             AS view_to_cart_pct,
  ROUND(SAFE_DIVIDE(SUM(purchased), COUNT(*)) * 100, 2)      AS conversion_rate_pct,
  ROUND(SUM(revenue_usd), 2)                                 AS revenue_usd,
  ROUND(SAFE_DIVIDE(SUM(revenue_usd), SUM(SUM(revenue_usd)) OVER ()) * 100, 2)
                                                             AS revenue_share_pct
FROM `my-project-funnel-475721.funnel_analysis.session_funnel`
GROUP BY device_type
ORDER BY revenue_usd DESC;

-- 6b. Mobile deep-dive: browser x operating system
SELECT
  browser,
  operating_system,
  COUNT(*)                                                   AS sessions,
  SUM(purchased)                                             AS purchase_sessions,
  ROUND(SAFE_DIVIDE(SUM(purchased), COUNT(*)) * 100, 2)      AS conversion_rate_pct,
  ROUND(SUM(revenue_usd), 2)                                 AS revenue_usd
FROM `my-project-funnel-475721.funnel_analysis.session_funnel`
WHERE device_type = 'mobile'
GROUP BY browser, operating_system
HAVING sessions >= 100
ORDER BY conversion_rate_pct DESC;

-- 6c. By channel group (cleanest view of marketing channels)
SELECT
  channel_group,
  COUNT(*)                                                   AS sessions,
  SUM(purchased)                                             AS purchase_sessions,
  ROUND(SAFE_DIVIDE(SUM(purchased), COUNT(*)) * 100, 2)      AS conversion_rate_pct,
  ROUND(SUM(revenue_usd), 2)                                 AS revenue_usd,
  ROUND(SAFE_DIVIDE(SUM(revenue_usd), SUM(transactions)), 2) AS avg_order_value_usd
FROM `my-project-funnel-475721.funnel_analysis.session_funnel`
GROUP BY channel_group
ORDER BY revenue_usd DESC;

-- 6d. By traffic source / medium (top 20 by revenue)
SELECT
  traffic_source,
  traffic_medium,
  COUNT(*)                                                   AS sessions,
  COUNT(DISTINCT visitor_id)                                 AS visitors,
  SUM(purchased)                                             AS purchase_sessions,
  ROUND(SAFE_DIVIDE(SUM(purchased), COUNT(*)) * 100, 2)      AS conversion_rate_pct,
  ROUND(SUM(revenue_usd), 2)                                 AS revenue_usd
FROM `my-project-funnel-475721.funnel_analysis.session_funnel`
GROUP BY traffic_source, traffic_medium
HAVING sessions >= 500
ORDER BY revenue_usd DESC
LIMIT 20;

-- 6e. By country (top 15 by revenue)
SELECT
  country,
  COUNT(*)                                                   AS sessions,
  COUNT(DISTINCT visitor_id)                                 AS visitors,
  SUM(transactions)                                          AS transactions,
  ROUND(SAFE_DIVIDE(SUM(purchased), COUNT(*)) * 100, 2)      AS conversion_rate_pct,
  ROUND(SUM(revenue_usd), 2)                                 AS revenue_usd,
  ROUND(SAFE_DIVIDE(SUM(revenue_usd), SUM(transactions)), 2) AS avg_order_value_usd
FROM `my-project-funnel-475721.funnel_analysis.session_funnel`
GROUP BY country
HAVING sessions >= 500
ORDER BY revenue_usd DESC
LIMIT 15;


/* =====================================================================
   7. TREND OVER TIME
   ===================================================================== */

-- 7a. Daily
SELECT
  session_date,
  COUNT(*)                                                   AS sessions,
  COUNT(DISTINCT visitor_id)                                 AS visitors,
  SUM(purchased)                                             AS purchase_sessions,
  ROUND(SAFE_DIVIDE(SUM(purchased), COUNT(*)) * 100, 2)      AS conversion_rate_pct,
  ROUND(SUM(revenue_usd), 2)                                 AS revenue_usd
FROM `my-project-funnel-475721.funnel_analysis.session_funnel`
GROUP BY session_date
ORDER BY session_date;

-- 7b. Monthly
SELECT
  DATE_TRUNC(session_date, MONTH)                            AS month,
  COUNT(*)                                                   AS sessions,
  SUM(purchased)                                             AS purchase_sessions,
  ROUND(SAFE_DIVIDE(SUM(purchased), COUNT(*)) * 100, 2)      AS conversion_rate_pct,
  ROUND(SUM(revenue_usd), 2)                                 AS revenue_usd
FROM `my-project-funnel-475721.funnel_analysis.session_funnel`
GROUP BY month
ORDER BY month;


/* =====================================================================
   8. PRODUCT PERFORMANCE
   Which products get added to cart but don't convert?
   ===================================================================== */

SELECT
  product_sku,
  ANY_VALUE(product_name)                                    AS product_name,
  ANY_VALUE(product_category)                                AS product_category,
  COUNT(DISTINCT IF(ecommerce_action = '2',
        CONCAT(visitor_id, '-', CAST(session_id AS STRING)), NULL)) AS detail_view_sessions,
  COUNT(DISTINCT IF(ecommerce_action = '3',
        CONCAT(visitor_id, '-', CAST(session_id AS STRING)), NULL)) AS add_to_cart_sessions,
  COUNT(DISTINCT IF(ecommerce_action = '6',
        CONCAT(visitor_id, '-', CAST(session_id AS STRING)), NULL)) AS purchase_sessions,
  SUM(IF(ecommerce_action = '6', product_quantity, 0))       AS units_sold,
  ROUND(SUM(IF(ecommerce_action = '6', product_revenue_micros, 0)) / 1e6, 2)
                                                             AS product_revenue_usd,
  ROUND(SAFE_DIVIDE(
        COUNT(DISTINCT IF(ecommerce_action = '6', CONCAT(visitor_id, '-', CAST(session_id AS STRING)), NULL)),
        COUNT(DISTINCT IF(ecommerce_action = '3', CONCAT(visitor_id, '-', CAST(session_id AS STRING)), NULL))
        ) * 100, 2)                                          AS cart_to_purchase_pct
FROM `my-project-funnel-475721.funnel_analysis.ga_products_flattened`
GROUP BY product_sku
HAVING add_to_cart_sessions >= 50
ORDER BY product_revenue_usd DESC
LIMIT 25;

CREATE OR REPLACE TABLE `my-project-funnel-475721.funnel_analysis.product_performance` AS
SELECT
  product_sku,
  ANY_VALUE(product_name)     AS product_name,
  ANY_VALUE(product_category) AS product_category,
  COUNT(DISTINCT IF(ecommerce_action = '2',
        CONCAT(visitor_id, '-', CAST(session_id AS STRING)), NULL)) AS detail_view_sessions,
  COUNT(DISTINCT IF(ecommerce_action = '3',
        CONCAT(visitor_id, '-', CAST(session_id AS STRING)), NULL)) AS add_to_cart_sessions,
  COUNT(DISTINCT IF(ecommerce_action = '6',
        CONCAT(visitor_id, '-', CAST(session_id AS STRING)), NULL)) AS purchase_sessions,
  SUM(IF(ecommerce_action = '6', product_quantity, 0)) AS units_sold,
  ROUND(SUM(IF(ecommerce_action = '6', product_revenue_micros, 0)) / 1e6, 2) AS product_revenue_usd,
  ROUND(SAFE_DIVIDE(
        COUNT(DISTINCT IF(ecommerce_action = '6', CONCAT(visitor_id, '-', CAST(session_id AS STRING)), NULL)),
        COUNT(DISTINCT IF(ecommerce_action = '3', CONCAT(visitor_id, '-', CAST(session_id AS STRING)), NULL))
        ) * 100, 2) AS cart_to_purchase_pct
FROM `my-project-funnel-475721.funnel_analysis.ga_products_flattened`
GROUP BY product_sku
HAVING add_to_cart_sessions >= 50;
