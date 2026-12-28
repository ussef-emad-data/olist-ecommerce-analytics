/* Safe, repeatable target column for the second OrderItems derived value. */
USE OlistAnalytics;
GO
IF COL_LENGTH('Stg.OrderItems', 'freight_share_ratio') IS NULL
    ALTER TABLE Stg.OrderItems ADD freight_share_ratio decimal(10,6) NULL;
GO
