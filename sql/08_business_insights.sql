USE OlistAnalytics;
SET NOCOUNT ON;
PRINT 'KPI Snapshot (all modeled orders/items)';
SELECT
    COUNT_BIG(*) AS OrderItemRows,
    COUNT(DISTINCT order_id) AS OrdersWithItems,
    SUM(NetLineAmount) AS ProductSalesBRL,
    SUM(FreightValue) AS FreightBRL,
    AVG(CAST(NetLineAmount AS decimal(18,2))) AS AverageLineAmountBRL,
    SUM(NetLineAmount) / NULLIF(COUNT(DISTINCT order_id), 0) AS AverageProductSalesPerOrderBRL
FROM DW.FactOrderItems;
PRINT 'Top 5 Sales Months (product revenue + freight)';
SELECT TOP (5) YEAR(PurchaseDate) AS SalesYear, MONTH(PurchaseDate) AS SalesMonth,
       COUNT(DISTINCT order_id) AS Orders,
       SUM(NetLineAmount+FreightValue) AS SalesIncludingFreightBRL
FROM DW.FactOrderItems
GROUP BY YEAR(PurchaseDate),MONTH(PurchaseDate)
ORDER BY SalesIncludingFreightBRL DESC;PRINT 'Order Status Mix';
SELECT OrderStatus, COUNT_BIG(*) AS Orders,
       CAST(100.0 * COUNT_BIG(*) / SUM(COUNT_BIG(*)) OVER () AS decimal(6,2)) AS PctOfOrders
FROM DW.FactOrders
GROUP BY OrderStatus
ORDER BY Orders DESC;
PRINT 'Delivered Order Timeliness';
SELECT COUNT_BIG(*) AS DeliveredWithEstimate,
       SUM(CASE WHEN DeliveredDate <= EstimatedDate THEN CONVERT(bigint,1) ELSE CONVERT(bigint,0) END) AS OnTimeOrders,
       SUM(CASE WHEN DeliveredDate > EstimatedDate THEN CONVERT(bigint,1) ELSE CONVERT(bigint,0) END) AS LateOrders,
       CAST(100.0 * SUM(CASE WHEN DeliveredDate <= EstimatedDate THEN 1.0 ELSE 0.0 END) / NULLIF(COUNT_BIG(*),0) AS decimal(6,2)) AS OnTimePct,
       AVG(CAST(DeliveryDays AS decimal(10,2))) AS AverageDeliveryDays,
       AVG(CASE WHEN LateDays > 0 THEN CAST(LateDays AS decimal(10,2)) END) AS AverageLateDays_WhenLate
FROM DW.FactOrders
WHERE OrderStatus = 'delivered' AND DeliveredDate IS NOT NULL AND EstimatedDate IS NOT NULL;
PRINT 'Top 10 Product Categories';
SELECT TOP (10) COALESCE(NULLIF(p.category_en,N''),N'(unknown)') AS Category,
       COUNT_BIG(*) AS ItemLines, COUNT(DISTINCT f.order_id) AS Orders,
       SUM(f.NetLineAmount) AS ProductSalesBRL,
       SUM(f.NetLineAmount+f.FreightValue) AS SalesIncludingFreightBRL
FROM DW.FactOrderItems AS f
JOIN DW.DimProduct AS p ON p.ProductKey=f.ProductKey
GROUP BY COALESCE(NULLIF(p.category_en,N''),N'(unknown)')
ORDER BY ProductSalesBRL DESC;
PRINT 'Top 10 Customer States';
SELECT TOP (10) c.state AS CustomerState,
       COUNT(DISTINCT f.order_id) AS Orders,
       SUM(f.NetLineAmount) AS ProductSalesBRL
FROM DW.FactOrderItems AS f
JOIN DW.DimCustomer AS c ON c.CustomerKey=f.CustomerKey
GROUP BY c.state
ORDER BY ProductSalesBRL DESC;
PRINT 'Payment Method Mix';
SELECT payment_type, COUNT_BIG(*) AS PaymentRows,
       SUM(payment_value) AS PaymentBRL,
       CAST(100.0 * SUM(payment_value) / NULLIF(SUM(SUM(payment_value)) OVER (),0) AS decimal(6,2)) AS PctOfPaymentValue
FROM DW.FactPayments
GROUP BY payment_type
ORDER BY PaymentBRL DESC;
PRINT 'Review Score Distribution';
SELECT ReviewScore, COUNT_BIG(*) AS Orders,
       CAST(100.0 * COUNT_BIG(*) / SUM(COUNT_BIG(*)) OVER () AS decimal(6,2)) AS PctOfReviewedOrders
FROM DW.FactOrders
WHERE ReviewScore IS NOT NULL
GROUP BY ReviewScore
ORDER BY ReviewScore;
PRINT 'Seller Concentration by State';
SELECT TOP (5) state AS SellerState, COUNT_BIG(*) AS Sellers,
       CAST(100.0*COUNT_BIG(*)/SUM(COUNT_BIG(*)) OVER() AS decimal(6,2)) AS PctOfSellers
FROM DW.DimSeller
GROUP BY state
ORDER BY Sellers DESC;PRINT 'Category Review Averages (orders containing the category)';
;WITH OrderCategoryReview AS (
    SELECT DISTINCT f.order_id,
           COALESCE(NULLIF(p.category_en,N''),N'(unknown)') AS Category,
           o.ReviewScore
    FROM DW.FactOrderItems AS f
    JOIN DW.DimProduct AS p ON p.ProductKey=f.ProductKey
    JOIN DW.FactOrders AS o ON o.order_id=f.order_id
    WHERE o.ReviewScore IS NOT NULL
)
SELECT TOP (10) Category, COUNT_BIG(*) AS ReviewedOrders,
       AVG(ReviewScore) AS AverageReviewScore
FROM OrderCategoryReview
GROUP BY Category
HAVING COUNT_BIG(*)>=100
ORDER BY AverageReviewScore ASC, ReviewedOrders DESC;


