/* =====================================================================
   15_ssis_split_warehouse_load.sql
   Splits the warehouse build into SSIS-friendly steps so the package can
   load dimensions BEFORE facts, and load DW.FactOrderItems through an SSIS
   Data Flow (OLE DB Source -> Lookups -> Conditional Split -> Union All).

   Control Flow order in Package.dtsx:
     1. Clear Required Staging Tables         (Execute SQL)
     2. 8 staging Data Flows (CSV + Excel)    (Data Flow)
     3. Load Dimensions                       (Execute SQL -> returns RunID)
     4. Load Order and Payment Facts          (Execute SQL)
     5. Load FactOrderItems via Lookups       (Data Flow)
     6. Finalize Audit and Validate           (Execute SQL)

   Safe to run more than once (CREATE OR ALTER / IF COL_LENGTH ...).
   DW.RebuildWarehouse is kept unchanged as an SQL-only fallback.
   ===================================================================== */
USE OlistAnalytics;
GO
SET ANSI_NULLS ON;
GO
SET QUOTED_IDENTIFIER ON;
GO

/* Extra audit columns: row counts captured by SSIS Row Count variables. */
IF COL_LENGTH('Audit.ETLRun','FileRowsLoaded') IS NULL
  ALTER TABLE Audit.ETLRun ADD FileRowsLoaded bigint NULL;     -- OrderItems CSV rows (User::OrderItemsRowCount)
IF COL_LENGTH('Audit.ETLRun','ExtractedRows') IS NULL
  ALTER TABLE Audit.ETLRun ADD ExtractedRows bigint NULL;      -- rows read by OLE DB Source (User::FOI_ExtractedRows)
GO

/* ---------------------------------------------------------------------
   Step 3: start the audit run, clear the warehouse, load the dimensions.
   Returns one row (RunID) that SSIS stores in User::RunID.
   Duplicate rule: one row per business key (GROUP BY / UNIQUE constraint).
   --------------------------------------------------------------------- */
CREATE OR ALTER PROCEDURE DW.LoadDimensions
AS
BEGIN
  SET NOCOUNT ON;
  SET XACT_ABORT ON;
  IF NOT EXISTS (SELECT 1 FROM Stg.OrderItems)
    THROW 51000, 'Cannot load the warehouse: Stg.OrderItems is empty. Load staging sources first.', 1;

  DECLARE @RunID int;
  INSERT Audit.ETLRun(PackageName,RunStatus,Notes)
  VALUES(N'Olist_Load.dtsx','Started',N'SSIS: dimensions -> order facts -> FactOrderItems data flow');
  SET @RunID = SCOPE_IDENTITY();

  BEGIN TRY
    BEGIN TRANSACTION;
    /* Repeatability: clear facts first (FK order), then dimensions. */
    DELETE FROM Reject.BadOrderItems;
    DELETE FROM DW.FactOrderItems;
    DELETE FROM DW.FactPayments;
    DELETE FROM DW.FactOrders;
    DELETE FROM DW.DimProduct;
    DELETE FROM DW.DimSeller;
    DELETE FROM DW.DimCustomer;

    INSERT DW.DimCustomer(customer_id,customer_unique_id,zip_prefix,city,state)
    SELECT customer_id, MAX(customer_unique_id), MAX(customer_zip_code_prefix), MAX(customer_city), MAX(customer_state)
    FROM Stg.Customers WHERE NULLIF(LTRIM(RTRIM(customer_id)),'') IS NOT NULL
    GROUP BY customer_id;

    INSERT DW.DimProduct(product_id,category_pt,category_en,weight_g,length_cm,height_cm,width_cm)
    SELECT p.product_id, p.product_category_name, t.product_category_name_english,
           TRY_CONVERT(decimal(12,2),p.product_weight_g), TRY_CONVERT(decimal(10,2),p.product_length_cm),
           TRY_CONVERT(decimal(10,2),p.product_height_cm), TRY_CONVERT(decimal(10,2),p.product_width_cm)
    FROM Stg.Products p
    LEFT JOIN Stg.CategoryTranslation t ON t.product_category_name = p.product_category_name
    WHERE NULLIF(LTRIM(RTRIM(p.product_id)),'') IS NOT NULL;

    INSERT DW.DimSeller(seller_id,zip_prefix,city,state)
    SELECT seller_id, MAX(seller_zip_code_prefix), MAX(seller_city), MAX(seller_state)
    FROM Stg.Sellers WHERE NULLIF(LTRIM(RTRIM(seller_id)),'') IS NOT NULL
    GROUP BY seller_id;
    COMMIT TRANSACTION;
  END TRY
  BEGIN CATCH
    IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
    UPDATE Audit.ETLRun SET FinishedAt=SYSUTCDATETIME(), RunStatus='Failed', Notes=LEFT(ERROR_MESSAGE(),1000)
    WHERE RunID=@RunID;
    THROW;
  END CATCH;

  SELECT @RunID AS RunID;
END;
GO

/* ---------------------------------------------------------------------
   Step 4: order-level and payment-level facts (need DimCustomer).
   FactOrderItems is NOT loaded here: SSIS loads it in a Data Flow.
   --------------------------------------------------------------------- */
CREATE OR ALTER PROCEDURE DW.LoadOrderFacts
  @RunID int
AS
BEGIN
  SET NOCOUNT ON;
  SET XACT_ABORT ON;
  BEGIN TRY
    BEGIN TRANSACTION;
    ;WITH item_totals AS (
      SELECT order_id, SUM(TRY_CONVERT(decimal(18,2),price)) AS ItemRevenue,
             SUM(TRY_CONVERT(decimal(18,2),freight_value)) AS FreightRevenue
      FROM Stg.OrderItems GROUP BY order_id
    ), payment_totals AS (
      SELECT order_id, SUM(TRY_CONVERT(decimal(18,2),payment_value)) AS PaymentTotal
      FROM Stg.Payments GROUP BY order_id
    ), review_per_order AS (
      SELECT order_id, AVG(TRY_CONVERT(decimal(5,2),review_score)) AS ReviewScore
      FROM Stg.Reviews WHERE TRY_CONVERT(decimal(5,2),review_score) BETWEEN 1 AND 5 GROUP BY order_id
    ), order_base AS (
      SELECT o.*,
             TRY_CONVERT(datetime2(0),NULLIF(LTRIM(RTRIM(o.order_purchase_timestamp)),'')) AS purchase_dt,
             TRY_CONVERT(datetime2(0),NULLIF(LTRIM(RTRIM(o.order_approved_at)),'')) AS approval_dt,
             TRY_CONVERT(datetime2(0),NULLIF(LTRIM(RTRIM(o.order_delivered_carrier_date)),'')) AS carrier_dt,
             TRY_CONVERT(datetime2(0),NULLIF(LTRIM(RTRIM(o.order_delivered_customer_date)),'')) AS delivery_dt,
             TRY_CONVERT(datetime2(0),NULLIF(LTRIM(RTRIM(o.order_estimated_delivery_date)),'')) AS estimated_dt
      FROM Stg.Orders o
    )
    INSERT DW.FactOrders(order_id,CustomerKey,PurchaseDate,ApprovalDate,CarrierDate,DeliveredDate,EstimatedDate,
                         OrderStatus,ItemRevenue,FreightRevenue,PaymentTotal,ReviewScore,DeliveryDays,LateDays)
    SELECT o.order_id, c.CustomerKey, CONVERT(date,o.purchase_dt), CONVERT(date,o.approval_dt),
           CONVERT(date,o.carrier_dt), CONVERT(date,o.delivery_dt), CONVERT(date,o.estimated_dt), o.order_status,
           COALESCE(i.ItemRevenue,0), COALESCE(i.FreightRevenue,0), COALESCE(p.PaymentTotal,0), r.ReviewScore,
           CASE WHEN o.delivery_dt IS NOT NULL AND o.purchase_dt IS NOT NULL THEN DATEDIFF(day,o.purchase_dt,o.delivery_dt) END,
           CASE WHEN o.delivery_dt IS NOT NULL AND o.estimated_dt IS NOT NULL THEN DATEDIFF(day,o.estimated_dt,o.delivery_dt) END
    FROM order_base o
    LEFT JOIN DW.DimCustomer c ON c.customer_id = o.customer_id
    LEFT JOIN item_totals i ON i.order_id = o.order_id
    LEFT JOIN payment_totals p ON p.order_id = o.order_id
    LEFT JOIN review_per_order r ON r.order_id = o.order_id
    WHERE NULLIF(LTRIM(RTRIM(o.order_id)),'') IS NOT NULL;

    INSERT DW.FactPayments(order_id,payment_sequential,CustomerKey,PurchaseDate,payment_type,payment_installments,payment_value)
    SELECT p.order_id, TRY_CONVERT(int,p.payment_sequential), o.CustomerKey, o.PurchaseDate, p.payment_type,
           TRY_CONVERT(int,p.payment_installments), TRY_CONVERT(decimal(18,2),p.payment_value)
    FROM Stg.Payments p
    LEFT JOIN DW.FactOrders o ON o.order_id = p.order_id
    WHERE TRY_CONVERT(int,p.payment_sequential) IS NOT NULL
      AND TRY_CONVERT(decimal(18,2),p.payment_value) IS NOT NULL
      AND TRY_CONVERT(decimal(18,2),p.payment_value) >= 0;
    COMMIT TRANSACTION;
  END TRY
  BEGIN CATCH
    IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
    UPDATE Audit.ETLRun SET FinishedAt=SYSUTCDATETIME(), RunStatus='Failed', Notes=LEFT(ERROR_MESSAGE(),1000)
    WHERE RunID=@RunID;
    THROW;
  END CATCH;
END;
GO

/* ---------------------------------------------------------------------
   Step 6: write SSIS row-count variables to the audit row and validate.
   Fails the package (THROW) if the counts do not reconcile.
   --------------------------------------------------------------------- */
CREATE OR ALTER PROCEDURE DW.FinishEtlRun
  @RunID int,
  @FileRows bigint,
  @ExtractedRows bigint,
  @AcceptedRows bigint,
  @RejectedRows bigint
AS
BEGIN
  SET NOCOUNT ON;
  DECLARE @FactRows bigint = (SELECT COUNT_BIG(*) FROM DW.FactOrderItems);
  DECLARE @RejectTableRows bigint = (SELECT COUNT_BIG(*) FROM Reject.BadOrderItems WHERE RunID=@RunID);
  DECLARE @StgRows bigint = (SELECT COUNT_BIG(*) FROM Stg.OrderItems);
  DECLARE @DupKeys int = (SELECT COUNT(*) FROM (SELECT order_id,order_item_id FROM DW.FactOrderItems
                                                GROUP BY order_id,order_item_id HAVING COUNT(*)>1) d);
  DECLARE @Problem nvarchar(1000) =
    CASE WHEN @ExtractedRows <> @AcceptedRows + @RejectedRows THEN N'Extracted <> Accepted + Rejected'
         WHEN @ExtractedRows <> @StgRows THEN N'Extracted rows <> Stg.OrderItems rows'
         WHEN @FactRows <> @AcceptedRows THEN N'DW.FactOrderItems rows <> Accepted row counter'
         WHEN @RejectTableRows <> @RejectedRows THEN N'Reject.BadOrderItems rows <> Rejected row counter'
         WHEN @DupKeys > 0 THEN N'Duplicate (order_id, order_item_id) in DW.FactOrderItems'
    END;

  UPDATE Audit.ETLRun
     SET FinishedAt = SYSUTCDATETIME(),
         RunStatus = CASE WHEN @Problem IS NULL THEN 'Succeeded' ELSE 'Failed' END,
         FileRowsLoaded = @FileRows,
         ExtractedRows = @ExtractedRows,
         SourceRows = @StgRows,
         AcceptedRows = @AcceptedRows,
         RejectedRows = @RejectedRows,
         Notes = COALESCE(N'Validation failed: ' + @Problem, Notes)
   WHERE RunID = @RunID;

  IF @Problem IS NOT NULL
  BEGIN
    DECLARE @msg nvarchar(2048) = N'ETL validation failed for RunID ' + CAST(@RunID AS nvarchar(20)) + N': ' + @Problem;
    THROW 51010, @msg, 1;
  END;
END;
GO
