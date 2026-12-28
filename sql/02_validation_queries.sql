USE OlistAnalytics;
GO
SET NOCOUNT ON;

-- Row counts across raw staging, dimensions, facts, and rejects.
SELECT 'Stg.CategoryTranslation' AS TableName, COUNT_BIG(*) AS RowsLoaded FROM Stg.CategoryTranslation
UNION ALL SELECT 'Stg.Customers', COUNT_BIG(*) FROM Stg.Customers
UNION ALL SELECT 'Stg.Orders', COUNT_BIG(*) FROM Stg.Orders
UNION ALL SELECT 'Stg.OrderItems', COUNT_BIG(*) FROM Stg.OrderItems
UNION ALL SELECT 'Stg.Payments', COUNT_BIG(*) FROM Stg.Payments
UNION ALL SELECT 'Stg.Products', COUNT_BIG(*) FROM Stg.Products
UNION ALL SELECT 'Stg.Reviews', COUNT_BIG(*) FROM Stg.Reviews
UNION ALL SELECT 'Stg.Sellers', COUNT_BIG(*) FROM Stg.Sellers
UNION ALL SELECT 'DW.DimCustomer', COUNT_BIG(*) FROM DW.DimCustomer
UNION ALL SELECT 'DW.DimProduct', COUNT_BIG(*) FROM DW.DimProduct
UNION ALL SELECT 'DW.DimSeller', COUNT_BIG(*) FROM DW.DimSeller
UNION ALL SELECT 'DW.FactOrders', COUNT_BIG(*) FROM DW.FactOrders
UNION ALL SELECT 'DW.FactOrderItems', COUNT_BIG(*) FROM DW.FactOrderItems
UNION ALL SELECT 'DW.FactPayments', COUNT_BIG(*) FROM DW.FactPayments
UNION ALL SELECT 'Reject.BadOrderItems', COUNT_BIG(*) FROM Reject.BadOrderItems
ORDER BY TableName;

-- Compare required staging counts with the source profile; the 1M-row geolocation file is intentionally excluded.
;WITH Expected AS (
    SELECT v.TableName, v.ExpectedRows
    FROM (VALUES
        (N'Stg.CategoryTranslation', CONVERT(bigint, 71)),
        (N'Stg.Customers', CONVERT(bigint, 99441)),
        (N'Stg.Orders', CONVERT(bigint, 99441)),
        (N'Stg.OrderItems', CONVERT(bigint, 112650)),
        (N'Stg.Payments', CONVERT(bigint, 103886)),
        (N'Stg.Products', CONVERT(bigint, 32951)),
        (N'Stg.Reviews', CONVERT(bigint, 99224)),
        (N'Stg.Sellers', CONVERT(bigint, 3095))
    ) v(TableName, ExpectedRows)
), Actual AS (
    SELECT N'Stg.CategoryTranslation' AS TableName, COUNT_BIG(*) AS ActualRows FROM Stg.CategoryTranslation
    UNION ALL SELECT N'Stg.Customers', COUNT_BIG(*) FROM Stg.Customers
    UNION ALL SELECT N'Stg.Orders', COUNT_BIG(*) FROM Stg.Orders
    UNION ALL SELECT N'Stg.OrderItems', COUNT_BIG(*) FROM Stg.OrderItems
    UNION ALL SELECT N'Stg.Payments', COUNT_BIG(*) FROM Stg.Payments
    UNION ALL SELECT N'Stg.Products', COUNT_BIG(*) FROM Stg.Products
    UNION ALL SELECT N'Stg.Reviews', COUNT_BIG(*) FROM Stg.Reviews
    UNION ALL SELECT N'Stg.Sellers', COUNT_BIG(*) FROM Stg.Sellers
)
SELECT e.TableName, e.ExpectedRows, a.ActualRows,
       CASE WHEN e.ExpectedRows = a.ActualRows THEN 'PASS' ELSE 'CHECK' END AS Status
FROM Expected e JOIN Actual a ON a.TableName = e.TableName
ORDER BY e.TableName;
-- SSIS transformed outputs; after the package run both error counts should be zero.
SELECT 'Missing converted item number' AS CheckName, COUNT_BIG(*) AS ErrorRows
FROM Stg.OrderItems WHERE order_item_id_int IS NULL
UNION ALL
SELECT 'Missing or mismatched line amount', COUNT_BIG(*)
FROM Stg.OrderItems
WHERE line_amount IS NULL
   OR ABS(line_amount - TRY_CONVERT(decimal(18,2), price) - TRY_CONVERT(decimal(18,2), freight_value)) > 0.01;
SELECT 'Missing or mismatched freight share ratio' AS CheckName, COUNT_BIG(*) AS ErrorRows
FROM Stg.OrderItems
WHERE freight_share_ratio IS NULL
   OR ABS(freight_share_ratio -
       TRY_CONVERT(decimal(18,6), freight_value) /
       NULLIF(TRY_CONVERT(decimal(18,6), price) + TRY_CONVERT(decimal(18,6), freight_value), 0)) > 0.000001;

-- Business-grain duplicate checks; each result should return zero rows.
SELECT order_id, payment_sequential, COUNT_BIG(*) AS duplicate_count
FROM DW.FactPayments GROUP BY order_id, payment_sequential HAVING COUNT_BIG(*) > 1;
SELECT order_id, COUNT_BIG(*) AS duplicate_count
FROM DW.FactOrders GROUP BY order_id HAVING COUNT_BIG(*) > 1;
SELECT order_id, order_item_id, COUNT_BIG(*) AS duplicate_count
FROM DW.FactOrderItems GROUP BY order_id, order_item_id HAVING COUNT_BIG(*) > 1;

-- Referential-integrity checks; each count should be zero.
SELECT 'FactOrders.CustomerKey' AS CheckName, COUNT_BIG(*) AS OrphanRows
FROM DW.FactOrders f WHERE NOT EXISTS (SELECT 1 FROM DW.DimCustomer d WHERE d.CustomerKey=f.CustomerKey)
UNION ALL
SELECT 'FactOrderItems.CustomerKey', COUNT_BIG(*)
FROM DW.FactOrderItems f WHERE NOT EXISTS (SELECT 1 FROM DW.DimCustomer d WHERE d.CustomerKey=f.CustomerKey)
UNION ALL
SELECT 'FactOrderItems.ProductKey', COUNT_BIG(*)
FROM DW.FactOrderItems f WHERE NOT EXISTS (SELECT 1 FROM DW.DimProduct d WHERE d.ProductKey=f.ProductKey)
UNION ALL
SELECT 'FactOrderItems.SellerKey', COUNT_BIG(*)
FROM DW.FactOrderItems f WHERE NOT EXISTS (SELECT 1 FROM DW.DimSeller d WHERE d.SellerKey=f.SellerKey)
UNION ALL
SELECT 'FactPayments.CustomerKey', COUNT_BIG(*)
FROM DW.FactPayments f WHERE NOT EXISTS (SELECT 1 FROM DW.DimCustomer d WHERE d.CustomerKey=f.CustomerKey)
ORDER BY CheckName;

-- Reconcile item revenue with detail rows; the result should return zero rows.
SELECT TOP (20) o.order_id, o.ItemRevenue, SUM(i.NetLineAmount) AS DetailRevenue,
       o.ItemRevenue - SUM(i.NetLineAmount) AS Difference
FROM DW.FactOrders o JOIN DW.FactOrderItems i ON i.order_id=o.order_id
GROUP BY o.order_id,o.ItemRevenue
HAVING ABS(o.ItemRevenue-SUM(i.NetLineAmount)) > 0.01
ORDER BY ABS(o.ItemRevenue-SUM(i.NetLineAmount)) DESC;

-- Reusable KPI baselines for checking the Power BI cards and measures.
SELECT SUM(NetLineAmount) AS NetItemSales,
       SUM(FreightValue) AS FreightSales,
       SUM(NetLineAmount + FreightValue) AS GrossSales,
       COUNT(DISTINCT order_id) AS OrdersWithItems
FROM DW.FactOrderItems;
SELECT SUM(payment_value) AS PaymentAmount, COUNT_BIG(*) AS PaymentTransactions
FROM DW.FactPayments;
-- Delivery quality: late orders and missing dates are visible, never silently removed.
SELECT OrderStatus, COUNT_BIG(*) AS Orders,
       SUM(CASE WHEN LateDays > 0 THEN 1 ELSE 0 END) AS LateOrders,
       SUM(CASE WHEN DeliveredDate IS NULL THEN 1 ELSE 0 END) AS NoDeliveryDate
FROM DW.FactOrders GROUP BY OrderStatus ORDER BY Orders DESC;

-- Latest ETL audit records.
SELECT TOP (20) * FROM Audit.ETLRun ORDER BY RunID DESC;
GO

-- Guard against blank source timestamps becoming SQL Server's 1900-01-01 sentinel.
SELECT N'SentinelDateCount' AS CheckName, COUNT_BIG(*) AS RowsFound
FROM DW.FactOrders
WHERE PurchaseDate='19000101' OR ApprovalDate='19000101' OR CarrierDate='19000101'
   OR DeliveredDate='19000101' OR EstimatedDate='19000101'
UNION ALL
SELECT N'NegativeDeliveredDayCount', COUNT_BIG(*)
FROM DW.FactOrders WHERE OrderStatus='delivered' AND DeliveryDays<0
UNION ALL
SELECT N'SentinelFactItemDateCount', COUNT_BIG(*)
FROM DW.FactOrderItems
WHERE PurchaseDate='19000101' OR ShippingLimitDate='19000101';
GO
