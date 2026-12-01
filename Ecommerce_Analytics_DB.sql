
use [ECOMMERCE ANALYTICS DATABASE];

-- 1. Total row count in our raw import
SELECT COUNT(*) AS Total_Raw_Rows FROM [Online Retail];

-- 2. Check for missing (NULL) Customer IDs or Descriptions
SELECT 
    COUNT(*) AS Rows_With_Null_Customer
FROM [Online Retail]
WHERE CustomerID IS NULL;

-- 3. Check for returned items (Negative Quantities)
SELECT 
    COUNT(*) AS Return_Transaction_Rows
FROM [Online Retail]
WHERE Quantity < 0;



-- NORMALIZE & CLEAN [Online Retail] INTO 4 TABLES
--------------------------------------------------


DROP TABLE IF EXISTS Ecomm_Order_Items;
DROP TABLE IF EXISTS Ecomm_Orders;
DROP TABLE IF EXISTS Ecomm_Products;
DROP TABLE IF EXISTS Ecomm_Customers;

-- 1. Create & Populate Clean Customers Table (Deduplicated by CustomerID)
WITH Clean_Customers_CTE AS (
    SELECT 
        CAST(CustomerID AS INT) AS Customer_ID,
        UPPER(TRIM(Country)) AS Country,
        MIN(InvoiceDate) AS First_Order_Date,
        ROW_NUMBER() OVER (
            PARTITION BY CAST(CustomerID AS INT) 
            ORDER BY MIN(InvoiceDate) ASC
        ) AS rn
    FROM [Online Retail]
    WHERE CustomerID IS NOT NULL
    GROUP BY CAST(CustomerID AS INT), UPPER(TRIM(Country))
)
SELECT 
    Customer_ID,
    Country,
    CAST(First_Order_Date AS DATE) AS First_Order_Date
INTO Ecomm_Customers
FROM Clean_Customers_CTE
WHERE rn = 1;

-- Add Primary Key to Ecomm_Customers
ALTER TABLE Ecomm_Customers ALTER COLUMN Customer_ID INT NOT NULL;
ALTER TABLE Ecomm_Customers ADD CONSTRAINT PK_Ecomm_Customers PRIMARY KEY (Customer_ID);


-- 2. Create & Populate Clean Products Table (Deduplicated by StockCode)
WITH Clean_Products_CTE AS (
    SELECT 
        UPPER(TRIM(StockCode)) AS Product_Code,
        UPPER(TRIM(Description)) AS Product_Name,
        ROUND(AVG(CAST(UnitPrice AS DECIMAL(10,2))), 2) AS Standard_Price,
        ROW_NUMBER() OVER (
            PARTITION BY UPPER(TRIM(StockCode)) 
            ORDER BY COUNT(*) DESC
        ) AS rn
    FROM [Online Retail]
    WHERE StockCode IS NOT NULL 
      AND Description IS NOT NULL 
      AND UnitPrice > 0
    GROUP BY UPPER(TRIM(StockCode)), UPPER(TRIM(Description))
)
SELECT 
    Product_Code,
    Product_Name,
    Standard_Price
INTO Ecomm_Products
FROM Clean_Products_CTE
WHERE rn = 1;

-- Add Primary Key to Ecomm_Products
ALTER TABLE Ecomm_Products ALTER COLUMN Product_Code NVARCHAR(50) NOT NULL;
ALTER TABLE Ecomm_Products ADD CONSTRAINT PK_Ecomm_Products PRIMARY KEY (Product_Code);


-- 3. Create & Populate Clean Orders Header Table (One row per InvoiceNo)
WITH Clean_Orders_CTE AS (
    SELECT 
        CAST(CAST(InvoiceNo AS BIGINT) AS VARCHAR(20)) AS Order_ID,
        CAST(CustomerID AS INT) AS Customer_ID,
        MIN(InvoiceDate) AS Order_Date,
        CASE 
            WHEN MIN(Quantity) < 0 THEN 'Returned'
            ELSE 'Completed'
        END AS Order_Status,
        ROW_NUMBER() OVER (
            PARTITION BY CAST(CAST(InvoiceNo AS BIGINT) AS VARCHAR(20))
            ORDER BY MIN(InvoiceDate) ASC
        ) AS rn
    FROM [Online Retail]
    WHERE InvoiceNo IS NOT NULL 
      AND CustomerID IS NOT NULL
    GROUP BY CAST(CAST(InvoiceNo AS BIGINT) AS VARCHAR(20)), CAST(CustomerID AS INT)
)
SELECT 
    Order_ID,
    Customer_ID,
    Order_Date,
    Order_Status
INTO Ecomm_Orders
FROM Clean_Orders_CTE
WHERE rn = 1;

-- Add Primary Key to Ecomm_Orders
ALTER TABLE Ecomm_Orders ALTER COLUMN Order_ID VARCHAR(20) NOT NULL;
ALTER TABLE Ecomm_Orders ADD CONSTRAINT PK_Ecomm_Orders PRIMARY KEY (Order_ID);


-- 4. Create & Populate Order_Items Fact Table (Transactional Line Items)
SELECT 
    IDENTITY(INT, 1, 1) AS Order_Item_ID,
    CAST(CAST(r.InvoiceNo AS BIGINT) AS VARCHAR(20)) AS Order_ID,
    UPPER(TRIM(r.StockCode)) AS Product_Code,
    CAST(r.Quantity AS INT) AS Quantity,
    CAST(r.UnitPrice AS DECIMAL(10, 2)) AS Unit_Price,
    CAST(r.Quantity * r.UnitPrice AS DECIMAL(12, 2)) AS Line_Revenue
INTO Ecomm_Order_Items
FROM [Online Retail] r
INNER JOIN Ecomm_Orders o 
    ON CAST(CAST(r.InvoiceNo AS BIGINT) AS VARCHAR(20)) = o.Order_ID
INNER JOIN Ecomm_Products p 
    ON UPPER(TRIM(r.StockCode)) = p.Product_Code
WHERE r.InvoiceNo IS NOT NULL 
  AND r.CustomerID IS NOT NULL 
  AND r.UnitPrice > 0;

-- Add Primary Key to Ecomm_Order_Items
ALTER TABLE Ecomm_Order_Items ADD CONSTRAINT PK_Ecomm_Order_Items PRIMARY KEY (Order_Item_ID);




-- MONTHLY REVENUE & MoM GROWTH % USING LAG()
---------------------------------------------


WITH Monthly_Sales_CTE AS (
    SELECT 
        FORMAT(o.Order_Date, 'yyyy-MM') AS Sales_Month,
        COUNT(DISTINCT o.Order_ID) AS Total_Orders,
        SUM(oi.Line_Revenue) AS Monthly_Revenue
    FROM Ecomm_Orders o
    INNER JOIN Ecomm_Order_Items oi 
        ON o.Order_ID = oi.Order_ID
    WHERE o.Order_Status = 'Completed' -- Exclude returned orders!
    GROUP BY FORMAT(o.Order_Date, 'yyyy-MM')
),
MoM_Growth_CTE AS (
    SELECT 
        Sales_Month,
        Total_Orders,
        Monthly_Revenue,
        LAG(Monthly_Revenue, 1) OVER (ORDER BY Sales_Month) AS Prev_Month_Revenue
    FROM Monthly_Sales_CTE
)
SELECT 
    Sales_Month,
    Total_Orders,
    Monthly_Revenue,
    Prev_Month_Revenue,
    ROUND(
        ((Monthly_Revenue - Prev_Month_Revenue) / NULLIF(Prev_Month_Revenue, 0)) * 100, 
        2
    ) AS MoM_Growth_Pct
FROM MoM_Growth_CTE
ORDER BY Sales_Month;





-- BUSINESS-FOCUSED REPORTING VIEWS
-----------------------------------


-- View 1: Monthly Revenue & MoM Growth Summary

GO
CREATE OR ALTER VIEW vw_Monthly_Revenue_Summary AS
WITH Monthly_Sales_CTE AS (
    SELECT 
        FORMAT(o.Order_Date, 'yyyy-MM') AS Sales_Month,
        COUNT(DISTINCT o.Order_ID) AS Total_Orders,
        COUNT(DISTINCT o.Customer_ID) AS Active_Customers,
        SUM(oi.Line_Revenue) AS Monthly_Revenue
    FROM Ecomm_Orders o
    INNER JOIN Ecomm_Order_Items oi 
        ON o.Order_ID = oi.Order_ID
    WHERE o.Order_Status = 'Completed'
    GROUP BY FORMAT(o.Order_Date, 'yyyy-MM')
),
MoM_Growth_CTE AS (
    SELECT 
        Sales_Month,
        Total_Orders,
        Active_Customers,
        Monthly_Revenue,
        LAG(Monthly_Revenue, 1) OVER (ORDER BY Sales_Month) AS Prev_Month_Revenue
    FROM Monthly_Sales_CTE
)
SELECT 
    Sales_Month,
    Total_Orders,
    Active_Customers,
    Monthly_Revenue,
    Prev_Month_Revenue,
    ROUND(
        ((Monthly_Revenue - Prev_Month_Revenue) / NULLIF(Prev_Month_Revenue, 0)) * 100, 
        2
    ) AS MoM_Growth_Pct
FROM MoM_Growth_CTE;
GO

-- View 2: Customer Lifetime Value (CLV) & Value Tier Segmentation
CREATE OR ALTER VIEW vw_Customer_Value_Analytics AS
WITH Customer_Metrics_CTE AS (
    SELECT 
        c.Customer_ID,
        c.Country,
        c.First_Order_Date,
        COUNT(DISTINCT o.Order_ID) AS Total_Orders,
        SUM(oi.Line_Revenue) AS Lifetime_Spend,
        MAX(o.Order_Date) AS Last_Order_Date
    FROM Ecomm_Customers c
    INNER JOIN Ecomm_Orders o 
        ON c.Customer_ID = o.Customer_ID
    INNER JOIN Ecomm_Order_Items oi 
        ON o.Order_ID = oi.Order_ID
    WHERE o.Order_Status = 'Completed'
    GROUP BY c.Customer_ID, c.Country, c.First_Order_Date
)
SELECT 
    Customer_ID,
    Country,
    First_Order_Date,
    Last_Order_Date,
    Total_Orders,
    Lifetime_Spend,
    CASE 
        WHEN Lifetime_Spend >= 5000 THEN 'VIP / Platinum'
        WHEN Lifetime_Spend >= 1000 THEN 'Gold'
        ELSE 'Standard'
    END AS Customer_Tier
FROM Customer_Metrics_CTE;
GO




-- PARAMETERIZED STORED PROCEDURE FOR REPORTING
-----------------------------------------------


CREATE OR ALTER PROCEDURE sp_GetSalesByDateRange
    @StartDate DATE,
    @EndDate DATE,
    @Country VARCHAR(50) = NULL -- Optional parameter (NULL means ALL countries!)
AS
BEGIN
    SET NOCOUNT ON;

    SELECT 
        p.Product_Code,
        p.Product_Name,
        COUNT(DISTINCT o.Order_ID) AS Total_Orders,
        SUM(oi.Quantity) AS Total_Units_Sold,
        SUM(oi.Line_Revenue) AS Total_Revenue,
        DENSE_RANK() OVER (ORDER BY SUM(oi.Line_Revenue) DESC) AS Revenue_Rank
    FROM Ecomm_Orders o
    INNER JOIN Ecomm_Customers c 
        ON o.Customer_ID = c.Customer_ID
    INNER JOIN Ecomm_Order_Items oi 
        ON o.Order_ID = oi.Order_ID
    INNER JOIN Ecomm_Products p 
        ON oi.Product_Code = p.Product_Code
    WHERE o.Order_Status = 'Completed'
      AND o.Order_Date >= @StartDate 
      AND o.Order_Date < DATEADD(DAY, 1, @EndDate)
      AND (@Country IS NULL OR c.Country = UPPER(TRIM(@Country)))
    GROUP BY p.Product_Code, p.Product_Name
    ORDER BY Revenue_Rank ASC;
END;
GO

-- Test the Stored Procedure for November 2011 in the United Kingdom!
EXEC sp_GetSalesByDateRange 
    @StartDate = '2011-11-01', 
    @EndDate = '2011-11-30', 
    @Country = 'UNITED KINGDOM';





-- INDEXING & QUERY PERFORMANCE OPTIMIZATION
--------------------------------------------


-- 1. Index on Ecomm_Orders to speed up Date Range filters, Status checks, and Customer joins
CREATE NONCLUSTERED INDEX IX_Ecomm_Orders_Date_Status
ON Ecomm_Orders (Order_Status, Order_Date)
INCLUDE (Customer_ID);

-- 2. Index on Ecomm_Order_Items to speed up Order_ID joins and Revenue aggregations
CREATE NONCLUSTERED INDEX IX_Ecomm_Order_Items_OrderID
ON Ecomm_Order_Items (Order_ID)
INCLUDE (Product_Code, Quantity, Line_Revenue);

-- 3. Test the Stored Procedure speed with STATISTICS IO & TIME ON!
SET STATISTICS IO, TIME ON;

EXEC sp_GetSalesByDateRange 
    @StartDate = '2011-11-01', 
    @EndDate = '2011-11-30', 
    @Country = 'UNITED KINGDOM';

SET STATISTICS IO, TIME OFF;