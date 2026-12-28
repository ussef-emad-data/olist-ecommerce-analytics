USE OlistAnalytics;
GO
SET NOCOUNT ON;

/* SQL reference for the planned SSIS Product and Seller Lookups.
   This is an audit query, not a replacement for SSIS Lookup components. */
WITH MatchFlags AS (
    SELECT
        i.order_id,
        i.order_item_id,
        CASE WHEN p.ProductKey IS NOT NULL THEN 1 ELSE 0 END AS ProductMatched,
        CASE WHEN s.SellerKey IS NOT NULL THEN 1 ELSE 0 END AS SellerMatched
    FROM Stg.OrderItems AS i
    LEFT JOIN DW.DimProduct AS p
        ON p.product_id = i.product_id
    LEFT JOIN DW.DimSeller AS s
        ON s.seller_id = i.seller_id
)
SELECT
    COUNT_BIG(*) AS SourceLineRows,
    SUM(CONVERT(bigint, ProductMatched)) AS ProductLookupMatches,
    SUM(CONVERT(bigint, SellerMatched)) AS SellerLookupMatches,
    SUM(CASE WHEN ProductMatched = 1 AND SellerMatched = 1 THEN CONVERT(bigint, 1) ELSE 0 END) AS MatchedBothRows,
    SUM(CASE WHEN ProductMatched = 0 AND SellerMatched = 0 THEN CONVERT(bigint, 1) ELSE 0 END) AS MissingBothRows,
    SUM(CASE WHEN ProductMatched = 0 AND SellerMatched = 1 THEN CONVERT(bigint, 1) ELSE 0 END) AS MissingProductOnlyRows,
    SUM(CASE WHEN ProductMatched = 1 AND SellerMatched = 0 THEN CONVERT(bigint, 1) ELSE 0 END) AS MissingSellerOnlyRows
FROM MatchFlags;
GO

/* Return actionable examples only if either Lookup has unmatched keys. */
SELECT TOP (100)
    i.order_id,
    i.order_item_id,
    i.product_id,
    p.ProductKey,
    i.seller_id,
    s.SellerKey,
    CASE
        WHEN p.ProductKey IS NULL AND s.SellerKey IS NULL THEN N'Missing product and seller'
        WHEN p.ProductKey IS NULL THEN N'Missing product'
        ELSE N'Missing seller'
    END AS LookupIssue
FROM Stg.OrderItems AS i
LEFT JOIN DW.DimProduct AS p
    ON p.product_id = i.product_id
LEFT JOIN DW.DimSeller AS s
    ON s.seller_id = i.seller_id
WHERE p.ProductKey IS NULL OR s.SellerKey IS NULL
ORDER BY i.order_id, i.order_item_id;
GO
