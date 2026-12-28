/* Idempotent rebuild from Stg. Run only after all source CSVs have been loaded to Stg. */
USE OlistAnalytics;
GO
SET ANSI_NULLS ON;
GO
SET QUOTED_IDENTIFIER ON;
GO
CREATE OR ALTER PROCEDURE DW.RebuildWarehouse
AS
BEGIN
  SET NOCOUNT ON;
  SET XACT_ABORT ON;
  IF NOT EXISTS (SELECT 1 FROM Stg.OrderItems)
    THROW 51000, 'Cannot rebuild the warehouse: Stg.OrderItems is empty. Load staging sources first.', 1;
  DECLARE @RunID int;
  INSERT Audit.ETLRun(PackageName,RunStatus,Notes) VALUES(N'Olist_Load.dtsx','Started',N'Rebuild from Stg');
  SET @RunID=SCOPE_IDENTITY();
  BEGIN TRY
  BEGIN TRANSACTION;
  DELETE FROM Reject.BadOrderItems;
  DELETE FROM DW.FactOrderItems;
  IF OBJECT_ID(N'DW.FactPayments',N'U') IS NOT NULL DELETE FROM DW.FactPayments;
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
  FROM Stg.Products p LEFT JOIN Stg.CategoryTranslation t
    ON t.product_category_name=p.product_category_name
  WHERE NULLIF(LTRIM(RTRIM(p.product_id)),'') IS NOT NULL;

  INSERT DW.DimSeller(seller_id,zip_prefix,city,state)
  SELECT seller_id,MAX(seller_zip_code_prefix),MAX(seller_city),MAX(seller_state)
  FROM Stg.Sellers WHERE NULLIF(LTRIM(RTRIM(seller_id)),'') IS NOT NULL GROUP BY seller_id;

  INSERT Reject.BadOrderItems(order_id,order_item_id,product_id,seller_id,price,freight_value,RejectReason,RunID)
  SELECT i.order_id,i.order_item_id,i.product_id,i.seller_id,i.price,i.freight_value,
         CASE WHEN TRY_CONVERT(int,i.order_item_id) IS NULL THEN N'Invalid order item number'
              WHEN TRY_CONVERT(decimal(18,2),i.price) IS NULL OR TRY_CONVERT(decimal(18,2),i.freight_value) IS NULL THEN N'Invalid price or freight value'
              WHEN TRY_CONVERT(decimal(18,2),i.price)<0 OR TRY_CONVERT(decimal(18,2),i.freight_value)<0 THEN N'Negative price or freight value'
              WHEN p.ProductKey IS NULL THEN N'Product lookup unmatched'
              WHEN s.SellerKey IS NULL THEN N'Seller lookup unmatched'
              WHEN o.order_id IS NULL THEN N'Order lookup unmatched' END,
         @RunID
  FROM Stg.OrderItems i
  LEFT JOIN Stg.Orders o ON o.order_id=i.order_id
  LEFT JOIN DW.DimProduct p ON p.product_id=i.product_id
  LEFT JOIN DW.DimSeller s ON s.seller_id=i.seller_id
  WHERE TRY_CONVERT(int,i.order_item_id) IS NULL
     OR TRY_CONVERT(decimal(18,2),i.price) IS NULL OR TRY_CONVERT(decimal(18,2),i.freight_value) IS NULL
     OR TRY_CONVERT(decimal(18,2),i.price)<0 OR TRY_CONVERT(decimal(18,2),i.freight_value)<0
     OR p.ProductKey IS NULL OR s.SellerKey IS NULL OR o.order_id IS NULL;

  ;WITH item_totals AS (
    SELECT order_id, SUM(TRY_CONVERT(decimal(18,2),price)) AS ItemRevenue,
           SUM(TRY_CONVERT(decimal(18,2),freight_value)) AS FreightRevenue
    FROM Stg.OrderItems GROUP BY order_id
  ), payment_totals AS (
    SELECT order_id,SUM(TRY_CONVERT(decimal(18,2),payment_value)) AS PaymentTotal
    FROM Stg.Payments GROUP BY order_id
  ), review_per_order AS (
    SELECT order_id,AVG(TRY_CONVERT(decimal(5,2),review_score)) AS ReviewScore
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
  SELECT o.order_id,c.CustomerKey,CONVERT(date,o.purchase_dt),CONVERT(date,o.approval_dt),
         CONVERT(date,o.carrier_dt),CONVERT(date,o.delivery_dt),CONVERT(date,o.estimated_dt),o.order_status,
         COALESCE(i.ItemRevenue,0),COALESCE(i.FreightRevenue,0),COALESCE(p.PaymentTotal,0),r.ReviewScore,
         CASE WHEN o.delivery_dt IS NOT NULL AND o.purchase_dt IS NOT NULL THEN DATEDIFF(day,o.purchase_dt,o.delivery_dt) END,
         CASE WHEN o.delivery_dt IS NOT NULL AND o.estimated_dt IS NOT NULL THEN DATEDIFF(day,o.estimated_dt,o.delivery_dt) END
  FROM order_base o LEFT JOIN DW.DimCustomer c ON c.customer_id=o.customer_id
  LEFT JOIN item_totals i ON i.order_id=o.order_id
  LEFT JOIN payment_totals p ON p.order_id=o.order_id
  LEFT JOIN review_per_order r ON r.order_id=o.order_id
  WHERE NULLIF(LTRIM(RTRIM(o.order_id)),'') IS NOT NULL;

  IF OBJECT_ID(N'DW.FactPayments',N'U') IS NOT NULL
  INSERT DW.FactPayments(order_id,payment_sequential,CustomerKey,PurchaseDate,payment_type,payment_installments,payment_value)
  SELECT p.order_id,TRY_CONVERT(int,p.payment_sequential),o.CustomerKey,o.PurchaseDate,p.payment_type,
         TRY_CONVERT(int,p.payment_installments),TRY_CONVERT(decimal(18,2),p.payment_value)
  FROM Stg.Payments p LEFT JOIN DW.FactOrders o ON o.order_id=p.order_id
  WHERE TRY_CONVERT(int,p.payment_sequential) IS NOT NULL
    AND TRY_CONVERT(decimal(18,2),p.payment_value) IS NOT NULL
    AND TRY_CONVERT(decimal(18,2),p.payment_value)>=0;
  INSERT DW.FactOrderItems(order_id,order_item_id,CustomerKey,ProductKey,SellerKey,PurchaseDate,ShippingLimitDate,
                           Quantity,UnitPrice,FreightValue)
  SELECT i.order_id, TRY_CONVERT(int,i.order_item_id), c.CustomerKey, p.ProductKey, s.SellerKey,
         CONVERT(date,TRY_CONVERT(datetime2(0),NULLIF(LTRIM(RTRIM(o.order_purchase_timestamp)),''))),
         CONVERT(date,TRY_CONVERT(datetime2(0),NULLIF(LTRIM(RTRIM(i.shipping_limit_date)),''))), 1,
         TRY_CONVERT(decimal(18,2),i.price), TRY_CONVERT(decimal(18,2),i.freight_value)
  FROM Stg.OrderItems i JOIN Stg.Orders o ON o.order_id=i.order_id
  LEFT JOIN DW.DimCustomer c ON c.customer_id=o.customer_id
  LEFT JOIN DW.DimProduct p ON p.product_id=i.product_id
  LEFT JOIN DW.DimSeller s ON s.seller_id=i.seller_id
  WHERE TRY_CONVERT(int,i.order_item_id) IS NOT NULL
    AND TRY_CONVERT(decimal(18,2),i.price) >= 0
    AND TRY_CONVERT(decimal(18,2),i.freight_value) >= 0
    AND p.ProductKey IS NOT NULL AND s.SellerKey IS NOT NULL;

  UPDATE Audit.ETLRun SET FinishedAt=SYSUTCDATETIME(),RunStatus='Succeeded',
      SourceRows=(SELECT COUNT_BIG(*) FROM Stg.OrderItems),
      AcceptedRows=(SELECT COUNT_BIG(*) FROM DW.FactOrderItems),
      RejectedRows=(SELECT COUNT_BIG(*) FROM Reject.BadOrderItems WHERE RunID=@RunID)
  WHERE RunID=@RunID;
  COMMIT TRANSACTION;
  END TRY
  BEGIN CATCH
    IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
    UPDATE Audit.ETLRun SET FinishedAt=SYSUTCDATETIME(),RunStatus='Failed',Notes=ERROR_MESSAGE()
    WHERE RunID=@RunID;
    THROW;
  END CATCH;
END;
GO
/* Execute after successful raw staging: EXEC DW.RebuildWarehouse; */



