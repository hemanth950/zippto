use hai;

select * from orders_cleaned;
select * from cost_rider_by_hour;
select * from stores;

-- adding hour column,net_revenue
alter table orders_cleaned
add chour int;

alter table orders_cleaned
add net_revenue float;

-- extracting hour, as a column
update orders_cleaned set chour=datepart(HOUR,created_at_ist);

update orders_cleaned set net_revenue=0.22*(gmv-discount)+delivery_fee;


-- check is our query exactly calculated


-- new table with rider cost for order
create or alter view vwOrders
as
select o.*,rider_cost_per_order,night_enabled
from orders_cleaned o 
inner join cost_rider_by_hour r on o.chour = r.[hour]
inner join stores s on s.store_id=o.store_id;

--creating
select * into Orders from vwOrders;
select * from Orders;



-- view for UNIT ECONOMICS
create or alter view vwUnitEconomics
as
select case when chour>=0 and chour<=4 then '00:00–04:00 (Night)'
when chour >4 and chour<=8 then '04:00–08:00 (Early Morning)'
when chour>8 and chour<=12 then '08:00–12:00 (Morning)'
when chour>12 and chour<=16 then '12:00–16:00 (Afternoon'
when chour>16 and chour<=20 then '16:00–20:00 (Evening)'
when chour>20 and chour<=24 then '20:00–24:00 (Late Evening)'
else '0' end as Hour_Band,
count(*) as 'Delivered Orders',
avg(gmv) as 'Avg GMV (₹)',
avg(discount) as 'Avg Discount',
avg(delivery_fee) as 'Avg Delivery Fee',
avg(net_revenue) as 'Avg Net Revenue',
2060800/count(*) as 'Avg Night Store Cost',
avg(net_revenue)-7-(2300/count(*))/count(*) as 'Margin Before Rider (₹)'
from veiworders
where [status] = 'DELIVERED'
group by 
case 
when chour>=0 and chour<=4 then '00:00–04:00 (Night)'
when chour >4 and chour<=8 then '04:00–08:00 (Early Morning)'
when chour>8 and chour<=12 then '08:00–12:00 (Morning)'
when chour>12 and chour<=16 then '12:00–16:00 (Afternoon'
when chour>16 and chour<=20 then '16:00–20:00 (Evening)'
when chour>20 and chour<=24 then '20:00–24:00 (Late Evening)'
else '0' end;


--view for Unit Economics
select * into UnitEconomics from vwUnitEconomics
order by Hour_Band;

select * from vwUnitEconomics;

-- night Orders
create or alter view vwCityHour
as
select city,
count(*) as 'Delivered Orders',
count(distinct(store_id)) as 'store_count',
avg(gmv) as 'Avg GMV (₹)',
avg(discount) as 'Avg Discount',
avg(net_revenue) as 'Avg Net Revenue',
round((2060800/count(*))/count(distinct(store_id)),2) as 'Avg Night Store Cost',
avg(net_revenue)-7-(2300/count(*))/count(*) as 'Margin Before Rider (₹)'
from veiworders
where [status] = 'DELIVERED' and chour>=0 and chour<=4 and night_enabled=1
group by city;

select * from vwCityHour;


-- to show NETGMV,del GMV, Refund GMV
select city,sum(case when status='DELIVERED' then gmv end) as 'del',
sum(case when status='REFUNDED' then gmv end) as 'ref'
from veiworders
where created_at_ist>'2026-09-28' and created_at_ist<'2026-11-22'
group by city

--calculating net gmv
select city,round(sum(case when status='DELIVERED' then gmv end),2)-
round(sum(case when status='REFUNDED' then gmv end),2) as 'NetGmv'
into netGmv 
from veiworders
where created_at_ist>'2026-09-28' and created_at_ist<'2026-11-22'
group by city

drop table netGmv;

select * from netGmv;

create or alter view vwAfterLaunch
as
select * from Orders
where created_at_ist>'2026-09-28'

select * from vwAfterLaunch;


-- NightOrdersAfterLunch


select * from NightOrdersShare;


-- contribution margin day * night
create or alter view vwCM_DN
as
select case when chour>=0 and chour<4 then '00:00–04:00 (Night)'
else '(DAY)' end as Hour_Band,
sum(rider_cost_per_order)/count(*) as avgRideCost,
count(*) as 'Delivered Orders',
avg(gmv) as 'Avg GMV (₹)',
avg(discount) as 'Avg Discount',
avg(delivery_fee) as 'Avg Delivery Fee',
avg(net_revenue) as 'Avg Net Revenue',
2300*56*count(distinct(case when night_enabled=1 and chour<4 then store_id end))/count(*) as 'Avg Night Store Cost',
avg(net_revenue)-7-(2300/count(*))/count(*) as 'Margin Before Rider (₹)'
from Orders
where [status] = 'DELIVERED'
group by case 
when chour>=0 and chour<4 then '00:00–04:00 (Night)'
else '(DAY)' end;

--creating

select * into MC_DAYNIGHT from vwCM_DN;


-- 7. Which **city** has the most negative contribution margin per night order?
create or alter view vwCitycontributionmargin
as
select city,case when chour>=0 and chour<4 then '00:00–04:00 (Night)'
else '(DAY)' end as Hour_Band,
sum(rider_cost_per_order)/count(*) as avgRideCost,
count(*) as 'Delivered Orders',
avg(gmv) as 'Avg GMV (₹)',
avg(discount) as 'Avg Discount',
avg(delivery_fee) as 'Avg Delivery Fee',
avg(net_revenue) as 'Avg Net Revenue',
2300*56*count(distinct(case when night_enabled=1 and chour<4 then store_id end))/count(*) as 'Avg Night Store Cost',
avg(net_revenue)-7-(2300/count(*))/count(*) as 'Margin Before Rider (₹)'
from Orders
where [status] = 'DELIVERED'
group by city, case 
when chour>=0 and chour<4 then '00:00–04:00 (Night)'
else '(DAY)' end;

select * into Citycontributionmargin from vwCitycontributionmargin
where Hour_Band='00:00–04:00 (Night)';


-- 12. Experiment: how many **night orders per assigned user** did the free-delivery group and the control group place since launch, and what is the % lift?
select * from experiment_assignment;

create or alter view vwExperiment
as
WITH night_orders_by_user AS (
    SELECT
        customer_id,
        COUNT(*) AS night_orders
    FROM orders_cleaned
    WHERE status = 'DELIVERED'
      AND DATEPART(HOUR, created_at_ist) BETWEEN 0 AND 3
      AND CAST(created_at_ist AS DATE) >= '2026-09-28'
    GROUP BY customer_id
),
user_level AS (
    SELECT
        e.customer_id,
        e.experiment_group, -- adjust to actual column name in experiment_assignment.csv
        COALESCE(n.night_orders, 0) AS night_orders
    FROM experiment_assignment e
    LEFT JOIN night_orders_by_user n
        ON e.customer_id = n.customer_id
)
SELECT
    experiment_group,
    COUNT(*) AS assigned_users,
    SUM(night_orders) AS total_night_orders,
    ROUND(AVG(CAST(night_orders AS FLOAT)), 4) AS night_orders_per_user,
    ROUND(100.0 * AVG(CASE WHEN night_orders >= 1 THEN 1.0 ELSE 0.0 END), 2) AS conversion_rate_pct
FROM user_level
GROUP BY experiment_group;

select * into Experiment from vwExperiment;





-- core