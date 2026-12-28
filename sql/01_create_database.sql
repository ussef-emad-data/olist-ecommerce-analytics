/* Olist project - SQL Server 2019+ / SQL Server Express
   Run in SSMS. This creates the empty landing, warehouse and audit structures. */
IF DB_ID(N'OlistAnalytics') IS NULL CREATE DATABASE OlistAnalytics;
GO
USE OlistAnalytics;
GO
IF SCHEMA_ID(N'Stg') IS NULL EXEC(N'CREATE SCHEMA Stg');
IF SCHEMA_ID(N'DW') IS NULL EXEC(N'CREATE SCHEMA DW');
IF SCHEMA_ID(N'Audit') IS NULL EXEC(N'CREATE SCHEMA Audit');
IF SCHEMA_ID(N'Reject') IS NULL EXEC(N'CREATE SCHEMA Reject');
GO
CREATE TABLE Audit.ETLRun (
  RunID int IDENTITY(1,1) PRIMARY KEY,
  PackageName nvarchar(200) NOT NULL,
  StartedAt datetime2(0) NOT NULL DEFAULT SYSUTCDATETIME(),
  FinishedAt datetime2(0) NULL,
  RunStatus varchar(20) NOT NULL DEFAULT 'Started',
  SourceRows bigint NULL, AcceptedRows bigint NULL, RejectedRows bigint NULL,
  Notes nvarchar(1000) NULL
);
GO
/* Raw landing tables: strings preserve source values; cast and validate in SSIS. */
CREATE TABLE Stg.Orders (
 order_id varchar(40) NOT NULL, customer_id varchar(40) NULL, order_status varchar(30) NULL,
 order_purchase_timestamp varchar(40) NULL, order_approved_at varchar(40) NULL,
 order_delivered_carrier_date varchar(40) NULL, order_delivered_customer_date varchar(40) NULL,
 order_estimated_delivery_date varchar(40) NULL
);
CREATE TABLE Stg.Customers (customer_id varchar(40) NOT NULL, customer_unique_id varchar(40) NULL,
 customer_zip_code_prefix varchar(20) NULL, customer_city nvarchar(120) NULL, customer_state char(2) NULL);
CREATE TABLE Stg.Products (product_id varchar(40) NOT NULL, product_category_name nvarchar(150) NULL,
 product_name_lenght varchar(20) NULL, product_description_lenght varchar(20) NULL,
 product_photos_qty varchar(20) NULL, product_weight_g varchar(30) NULL,
 product_length_cm varchar(30) NULL, product_height_cm varchar(30) NULL, product_width_cm varchar(30) NULL);
CREATE TABLE Stg.Sellers (seller_id varchar(40) NOT NULL, seller_zip_code_prefix varchar(20) NULL,
 seller_city nvarchar(120) NULL, seller_state char(2) NULL);
CREATE TABLE Stg.OrderItems (order_id varchar(40) NOT NULL, order_item_id varchar(20) NOT NULL,
 product_id varchar(40) NULL, seller_id varchar(40) NULL, shipping_limit_date varchar(40) NULL,
 price varchar(40) NULL, freight_value varchar(40) NULL,
 order_item_id_int int NULL, line_amount decimal(18,2) NULL,
 freight_share_ratio decimal(10,6) NULL);
CREATE TABLE Stg.Payments (order_id varchar(40) NOT NULL, payment_sequential varchar(20) NOT NULL,
 payment_type nvarchar(50) NULL, payment_installments varchar(20) NULL, payment_value varchar(40) NULL);
CREATE TABLE Stg.Reviews (review_id varchar(50) NULL, order_id varchar(40) NOT NULL,
 review_score varchar(20) NULL, review_comment_title nvarchar(4000) NULL,
 review_comment_message nvarchar(max) NULL, review_creation_date varchar(40) NULL,
 review_answer_timestamp varchar(40) NULL);
CREATE TABLE Stg.CategoryTranslation (product_category_name nvarchar(150) NULL,
 product_category_name_english nvarchar(150) NULL);
GO
CREATE TABLE DW.DimCustomer (CustomerKey int IDENTITY PRIMARY KEY, customer_id varchar(40) NOT NULL UNIQUE,
 customer_unique_id varchar(40) NULL, zip_prefix varchar(20) NULL, city nvarchar(120) NULL, state char(2) NULL);
CREATE TABLE DW.DimProduct (ProductKey int IDENTITY PRIMARY KEY, product_id varchar(40) NOT NULL UNIQUE,
 category_pt nvarchar(150) NULL, category_en nvarchar(150) NULL, weight_g decimal(12,2) NULL,
 length_cm decimal(10,2) NULL, height_cm decimal(10,2) NULL, width_cm decimal(10,2) NULL);
CREATE TABLE DW.DimSeller (SellerKey int IDENTITY PRIMARY KEY, seller_id varchar(40) NOT NULL UNIQUE,
 zip_prefix varchar(20) NULL, city nvarchar(120) NULL, state char(2) NULL);
CREATE TABLE DW.FactOrders (OrderKey bigint IDENTITY PRIMARY KEY, order_id varchar(40) NOT NULL UNIQUE,
 CustomerKey int NULL, PurchaseDate date NULL, ApprovalDate date NULL, CarrierDate date NULL,
 DeliveredDate date NULL, EstimatedDate date NULL, OrderStatus varchar(30) NULL,
 ItemRevenue decimal(18,2) NOT NULL DEFAULT 0, FreightRevenue decimal(18,2) NOT NULL DEFAULT 0,
 PaymentTotal decimal(18,2) NOT NULL DEFAULT 0, ReviewScore decimal(5,2) NULL,
 DeliveryDays int NULL, LateDays int NULL,
 CONSTRAINT FK_FactOrders_Customer FOREIGN KEY(CustomerKey) REFERENCES DW.DimCustomer(CustomerKey));
IF OBJECT_ID(N'DW.FactPayments',N'U') IS NULL
CREATE TABLE DW.FactPayments (PaymentKey bigint IDENTITY PRIMARY KEY, order_id varchar(40) NOT NULL,
 payment_sequential int NOT NULL, CustomerKey int NULL, PurchaseDate date NULL,
 payment_type nvarchar(50) NULL, payment_installments int NULL, payment_value decimal(18,2) NOT NULL,
 CONSTRAINT UQ_FactPayments UNIQUE(order_id,payment_sequential),
 CONSTRAINT FK_FactPayments_Customer FOREIGN KEY(CustomerKey) REFERENCES DW.DimCustomer(CustomerKey));CREATE TABLE DW.FactOrderItems (OrderItemKey bigint IDENTITY PRIMARY KEY, order_id varchar(40) NOT NULL,
 order_item_id int NOT NULL, CustomerKey int NULL, ProductKey int NULL, SellerKey int NULL,
 PurchaseDate date NULL, ShippingLimitDate date NULL, Quantity int NOT NULL DEFAULT 1,
 UnitPrice decimal(18,2) NOT NULL DEFAULT 0, FreightValue decimal(18,2) NOT NULL DEFAULT 0,
 NetLineAmount AS (UnitPrice * Quantity) PERSISTED,
 CONSTRAINT UQ_FactOrderItems UNIQUE(order_id,order_item_id),
 CONSTRAINT FK_FOI_Customer FOREIGN KEY(CustomerKey) REFERENCES DW.DimCustomer(CustomerKey),
 CONSTRAINT FK_FOI_Product FOREIGN KEY(ProductKey) REFERENCES DW.DimProduct(ProductKey),
 CONSTRAINT FK_FOI_Seller FOREIGN KEY(SellerKey) REFERENCES DW.DimSeller(SellerKey));
CREATE TABLE Reject.BadOrderItems (RejectKey bigint IDENTITY PRIMARY KEY, order_id varchar(40) NULL,
 order_item_id varchar(20) NULL, product_id varchar(40) NULL, seller_id varchar(40) NULL,
 price varchar(40) NULL, freight_value varchar(40) NULL, RejectReason nvarchar(300) NOT NULL,
 RunID int NOT NULL, RejectedAt datetime2(0) NOT NULL DEFAULT SYSUTCDATETIME());
GO
