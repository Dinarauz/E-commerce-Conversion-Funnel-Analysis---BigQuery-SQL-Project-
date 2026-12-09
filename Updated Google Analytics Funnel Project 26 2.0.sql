CREATE OR REPLACE TABLE `my-project-funnel-475721.funnel_analysis.funnel_stages` AS
WITH visitor_steps AS (
  SELECT visitor_id,
    MAX(viewed_product) AS viewed, MAX(added_to_cart) AS added,
    MAX(started_checkout) AS checked_out, MAX(purchased) AS bought
  FROM `my-project-funnel-475721.funnel_analysis.session_funnel`
  GROUP BY visitor_id
),
stages AS (
  SELECT 1 AS stage_order, 'Total Visitors' AS stage, COUNT(*) AS visitors_in_order, COUNT(*) AS visitors_any_order FROM visitor_steps
  UNION ALL SELECT 2, 'Product Detail View', SUM(viewed), SUM(viewed) FROM visitor_steps
  UNION ALL SELECT 3, 'Add to Cart', SUM(viewed*added), SUM(added) FROM visitor_steps
  UNION ALL SELECT 4, 'Checkout', SUM(viewed*added*checked_out), SUM(checked_out) FROM visitor_steps
  UNION ALL SELECT 5, 'Purchase', SUM(viewed*added*checked_out*bought), SUM(bought) FROM visitor_steps
)
SELECT stage_order, stage, visitors_in_order, visitors_any_order,
  ROUND(SAFE_DIVIDE(visitors_in_order, LAG(visitors_in_order) OVER (ORDER BY stage_order)) * 100, 2) AS pct_of_previous_stage,
  ROUND(SAFE_DIVIDE(visitors_in_order, FIRST_VALUE(visitors_in_order) OVER (ORDER BY stage_order)) * 100, 2) AS pct_of_total,
  LAG(visitors_in_order) OVER (ORDER BY stage_order) - visitors_in_order AS dropped_from_previous
FROM stages;

CREATE OR REPLACE TABLE `my-project-funnel-475721.funnel_analysis.cart_abandonment` AS
WITH visitor_flags AS (
  SELECT visitor_id, MAX(added_to_cart) AS added, MAX(purchased) AS bought
  FROM `my-project-funnel-475721.funnel_analysis.session_funnel`
  GROUP BY visitor_id
),
aov AS (
  SELECT SAFE_DIVIDE(SUM(revenue_usd), SUM(transactions)) AS avg_order_value
  FROM `my-project-funnel-475721.funnel_analysis.session_funnel`
  WHERE transactions > 0
)
SELECT
  COUNTIF(added = 1) AS cart_visitors,
  COUNTIF(added = 1 AND bought = 0) AS abandoned_cart_visitors,
  ROUND(SAFE_DIVIDE(COUNTIF(added = 1 AND bought = 0), COUNTIF(added = 1)) * 100, 2) AS abandonment_rate_pct,
  ROUND(MAX(a.avg_order_value), 2) AS avg_order_value_usd,
  ROUND(COUNTIF(added = 1 AND bought = 0) * MAX(a.avg_order_value), 2) AS max_lost_revenue_usd,
  ROUND(COUNTIF(added = 1 AND bought = 0) * MAX(a.avg_order_value) * 0.10, 2) AS recoverable_at_10pct_usd
FROM visitor_flags CROSS JOIN aov a;