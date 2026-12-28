USE OlistAnalytics;
SET NOCOUNT ON;
;WITH orders AS (
    SELECT COUNT(DISTINCT order_id) AS OrderCount,
           SUM(CASE WHEN OrderStatus='delivered' THEN 1 ELSE 0 END) AS DeliveredOrders,
           SUM(CASE WHEN OrderStatus='canceled' THEN 1 ELSE 0 END) AS CanceledOrders,
           SUM(CASE WHEN OrderStatus='delivered' AND LateDays>0 THEN 1 ELSE 0 END) AS LateOrders,
           AVG(CASE WHEN OrderStatus='delivered' AND DeliveryDays>=0 THEN CAST(DeliveryDays AS decimal(18,4)) END) AS AverageDeliveryDays
    FROM DW.FactOrders
), sales AS (
    SELECT SUM(NetLineAmount+FreightValue) AS GrossSales,
           SUM(NetLineAmount) AS ProductSales,
           SUM(FreightValue) AS Freight
    FROM DW.FactOrderItems
)
SELECT o.OrderCount,o.DeliveredOrders,o.CanceledOrders,
       CAST(100.0*o.CanceledOrders/NULLIF(o.OrderCount,0) AS decimal(10,4)) AS CancellationRatePct,
       CAST(s.GrossSales AS decimal(18,2)) AS GrossSalesBRL,
       CAST(s.ProductSales AS decimal(18,2)) AS ProductSalesBRL,
       CAST(s.Freight AS decimal(18,2)) AS FreightBRL,
       CAST(s.GrossSales/NULLIF(o.OrderCount,0) AS decimal(18,2)) AS AverageOrderValueBRL,
       o.LateOrders,
       CAST(100.0*o.LateOrders/NULLIF(o.DeliveredOrders,0) AS decimal(10,4)) AS LateDeliveryRatePct,
       CAST(o.AverageDeliveryDays AS decimal(10,4)) AS AverageDeliveryDays
FROM orders o CROSS JOIN sales s;

