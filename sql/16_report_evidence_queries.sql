-- Evidence queries for the final report (read-only). Run in SSMS against OlistAnalytics.
USE OlistAnalytics;
GO
-- 1) Row counts per layer
SELECT 'Stg' AS Layer, 'Stg.OrderItems' AS TableName, COUNT(*) AS Rows FROM Stg.OrderItems
UNION ALL SELECT 'DW','DW.DimCustomer',COUNT(*) FROM DW.DimCustomer
UNION ALL SELECT 'DW','DW.DimProduct',COUNT(*) FROM DW.DimProduct
UNION ALL SELECT 'DW','DW.DimSeller',COUNT(*) FROM DW.DimSeller
UNION ALL SELECT 'DW','DW.FactOrders',COUNT(*) FROM DW.FactOrders
UNION ALL SELECT 'DW','DW.FactOrderItems',COUNT(*) FROM DW.FactOrderItems
UNION ALL SELECT 'DW','DW.FactPayments',COUNT(*) FROM DW.FactPayments
UNION ALL SELECT 'Reject','Reject.BadOrderItems',COUNT(*) FROM Reject.BadOrderItems;

-- 2) Latest ETL audit runs
SELECT TOP 5 RunID, PackageName, RunStatus, StartedAt, FinishedAt, FileRowsLoaded, ExtractedRows, AcceptedRows, RejectedRows
FROM Audit.ETLRun ORDER BY RunID DESC;

-- 3) Business check: gross sales and delivery KPIs
SELECT CAST(SUM(NetLineAmount + FreightValue) AS decimal(18,2)) AS GrossSalesBRL,
       COUNT(DISTINCT order_id) AS OrdersWithItems
FROM DW.FactOrderItems;
