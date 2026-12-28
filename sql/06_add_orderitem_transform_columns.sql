/* Add nullable targets for SSIS-converted OrderItems values. Safe to rerun. */
USE OlistAnalytics;
GO
IF COL_LENGTH('Stg.OrderItems', 'order_item_id_int') IS NULL
    ALTER TABLE Stg.OrderItems ADD order_item_id_int int NULL;
IF COL_LENGTH('Stg.OrderItems', 'line_amount') IS NULL
    ALTER TABLE Stg.OrderItems ADD line_amount decimal(18,2) NULL;
GO
