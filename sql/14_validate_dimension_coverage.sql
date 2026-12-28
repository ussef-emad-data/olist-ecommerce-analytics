USE OlistAnalytics;
GO
SET NOCOUNT ON;

IF NOT EXISTS (SELECT 1 FROM Stg.OrderItems)
    THROW 51000, N'ETL stopped: Stg.OrderItems is empty; no dimension coverage can be certified.', 1;

IF EXISTS (
    SELECT 1
    FROM Stg.OrderItems AS i
    LEFT JOIN DW.DimProduct AS p ON p.product_id = i.product_id
    WHERE p.ProductKey IS NULL
)
    THROW 51001, N'ETL stopped: one or more Stg.OrderItems product IDs have no DW.DimProduct match.', 1;

IF EXISTS (
    SELECT 1
    FROM Stg.OrderItems AS i
    LEFT JOIN DW.DimSeller AS s ON s.seller_id = i.seller_id
    WHERE s.SellerKey IS NULL
)
    THROW 51002, N'ETL stopped: one or more Stg.OrderItems seller IDs have no DW.DimSeller match.', 1;

PRINT N'PASS: Stg.OrderItems is populated and every product and seller key resolves to its warehouse dimension.';
GO
