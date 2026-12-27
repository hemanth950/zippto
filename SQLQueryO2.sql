use hai;

--M4
-- Randomization Check (SRM)
SELECT
    experiment_group,
    COUNT(*) AS assigned_users,
    ROUND(100.0 * COUNT(*) / SUM(COUNT(*)) OVER (), 2) AS share_pct
INTO Randomization_Check
FROM experiment_assignment
GROUP BY experiment_group;

--core
CREATE OR ALTER VIEW vwCoreExpMetrics
as
WITH night_delivered AS (
    SELECT
        o.order_id,
        o.customer_id,
        o.store_id,
        CAST(o.created_at_ist AS DATE) AS order_date,
        DATEPART(HOUR, o.created_at_ist) AS order_hour,
        o.gmv,
        o.discount,
        o.delivery_fee,
        r.rider_cost_per_order,
        -- Net Revenue = 22% of (GMV - discount) + delivery fee
        (0.22 * (o.gmv - o.discount) + o.delivery_fee) AS net_revenue,
        COUNT(*) OVER (
            PARTITION BY o.store_id, CAST(o.created_at_ist AS DATE)
        ) AS store_night_orders
    FROM orders_cleaned o
    INNER JOIN cost_rider_by_hour r
        ON DATEPART(HOUR, o.created_at_ist) = r.hour
    WHERE o.status = 'DELIVERED'
      AND CAST(o.created_at_ist AS DATE) >= '2026-09-28'
      AND DATEPART(HOUR, o.created_at_ist) BETWEEN 0 AND 3
),
order_cm AS (
    SELECT
        n.order_id,
        n.customer_id,
        n.gmv,
        e.experiment_group,
        -- Contribution Margin = Net Revenue - Rider Cost - Packaging (7) - Allocated Night Store Cost (2300 / orders)
        n.net_revenue
            - n.rider_cost_per_order
            - 7.0
            - (2300.0 / n.store_night_orders) AS cm
    FROM night_delivered n
    INNER JOIN experiment_assignment e
        ON n.customer_id = e.customer_id
),
user_level AS (
    SELECT
        e.customer_id,
        e.experiment_group,
        COALESCE(COUNT(o.order_id), 0) AS night_orders,
        COALESCE(SUM(o.gmv), 0.0) AS total_gmv,
        COALESCE(SUM(o.cm), 0.0) AS total_cm,
        CASE WHEN COUNT(o.order_id) > 0 THEN 1.0 ELSE 0.0 END AS converted
    FROM experiment_assignment e
    LEFT JOIN order_cm o
        ON e.customer_id = o.customer_id
    GROUP BY e.customer_id, e.experiment_group
)
SELECT
    experiment_group,
    COUNT(*) AS assigned_users,
    SUM(CAST(converted AS INT)) AS converting_users,
    ROUND(100.0 * AVG(converted), 2) AS conversion_rate_pct,
    SUM(night_orders) AS total_night_orders,
    ROUND(AVG(CAST(night_orders AS FLOAT)), 4) AS orders_per_assigned_user,
    ROUND(AVG(CASE WHEN converted = 1 THEN CAST(night_orders AS FLOAT) END), 4) AS frequency_per_converter,
    ROUND(SUM(total_gmv) / NULLIF(SUM(night_orders), 0), 2) AS aov_inr,
    ROUND(SUM(total_cm) / NULLIF(SUM(night_orders), 0), 2) AS cm_per_order_inr,
    ROUND(AVG(total_cm), 2) AS cm_per_assigned_user_inr,
    -- Standard deviations (useful for 95% CI & Welch t-test)
    ROUND(STDEV(CAST(night_orders AS FLOAT)), 4) AS sd_orders_per_user,
    ROUND(STDEV(total_cm), 2) AS sd_cm_per_user
FROM user_level
GROUP BY experiment_group;

select * into CoreExpMetrics from vwCoreExpMetrics;

--Weekly Novelty Effect Check (Weeks 1–8 Since Launch)

CREATE OR ALTER VIEW vwWeeklyNovelty as 
WITH group_sizes AS (
    SELECT
        experiment_group,
        COUNT(*) AS assigned_users
    FROM experiment_assignment
    GROUP BY experiment_group
),
weekly_orders AS (
    SELECT
        (DATEDIFF(DAY, '2026-09-28', CAST(o.created_at_ist AS DATE)) / 7) + 1 AS week_num,
        e.experiment_group,
        COUNT(*) AS orders
    FROM orders_cleaned o
    INNER JOIN experiment_assignment e
        ON o.customer_id = e.customer_id
    WHERE o.status = 'DELIVERED'
      AND CAST(o.created_at_ist AS DATE) >= '2026-09-28'
      AND DATEPART(HOUR, o.created_at_ist) BETWEEN 0 AND 3
    GROUP BY
        (DATEDIFF(DAY, '2026-09-28', CAST(o.created_at_ist AS DATE)) / 7) + 1,
        e.experiment_group
),
weekly_opu AS (
    SELECT
        w.week_num,
        SUM(CASE WHEN w.experiment_group = 'control' THEN w.orders ELSE 0 END) AS control_orders,
        SUM(CASE WHEN w.experiment_group = 'free_delivery' THEN w.orders ELSE 0 END) AS treat_orders,
        MAX(CASE WHEN w.experiment_group = 'control' THEN 1.0 * w.orders / g.assigned_users END) AS ctrl_opu,
        MAX(CASE WHEN w.experiment_group = 'free_delivery' THEN 1.0 * w.orders / g.assigned_users END) AS treat_opu
    FROM weekly_orders w
    INNER JOIN group_sizes g
        ON w.experiment_group = g.experiment_group
    GROUP BY w.week_num
)
SELECT
    week_num,
    control_orders,
    treat_orders,
    ROUND(ctrl_opu, 4) AS ctrl_opu,
    ROUND(treat_opu, 4) AS treat_opu,
    ROUND(100.0 * (treat_opu - ctrl_opu) / NULLIF(ctrl_opu, 0), 2) AS lift_pct
FROM weekly_opu;

select * from WeeklyNovelty;