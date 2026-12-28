/* Read-only profile to confirm the derived ratio is mathematically defined. */
USE OlistAnalytics;
GO
WITH Parsed AS
(
    SELECT TRY_CONVERT(decimal(18,6), price) AS PriceValue,
           TRY_CONVERT(decimal(18,6), freight_value) AS FreightValue
    FROM Stg.OrderItems
), Ratios AS
(
    SELECT PriceValue,
           FreightValue,
           FreightValue / NULLIF(PriceValue + FreightValue, 0) AS FreightShareRatio
    FROM Parsed
)
SELECT COUNT_BIG(*) AS ItemRows,
       SUM(CONVERT(bigint, CASE WHEN PriceValue IS NULL OR FreightValue IS NULL
                                 OR PriceValue + FreightValue <= 0 THEN 1 ELSE 0 END)) AS InvalidOrZeroDenominatorRows,
       CONVERT(decimal(12,6), MIN(FreightShareRatio)) AS MinimumRatio,
       CONVERT(decimal(12,6), AVG(FreightShareRatio)) AS AverageRatio,
       CONVERT(decimal(12,6), MAX(FreightShareRatio)) AS MaximumRatio
FROM Ratios;
GO
