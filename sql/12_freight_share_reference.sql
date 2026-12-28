USE OlistAnalytics;
SET NOCOUNT ON;
SELECT CAST(SUM(FreightValue) AS decimal(18,2)) AS FreightBRL,
       CAST(SUM(NetLineAmount + FreightValue) AS decimal(18,2)) AS GrossSalesBRL,
       CAST(100.0 * SUM(FreightValue) /
            NULLIF(SUM(NetLineAmount + FreightValue), 0) AS decimal(10,4)) AS FreightShareOfGrossSalesPct
FROM DW.FactOrderItems;
