# SQL Server & ETL Engineering Portfolio

End-to-end **T-SQL & ETL Engineering** projects built in Microsoft SQL Server (SSMS), demonstrating relational modeling, automated Data Quality (DQ) gates, audit logging, ACID transaction control, and query performance optimization.

**Tech Stack:** Microsoft SQL Server (T-SQL) · SQL Server Management Studio (SSMS) · Git & GitHub

---

## Project 1: Automated ETL & Data Quality Validation Framework
**File:** [`SQL_ETL_FRAMEWORK.sql`](./SQL_ETL_FRAMEWORK.sql)

### Business Problem
Raw daily vendor feeds frequently arrive with missing keys, duplicate invoices, negative quantities, or orphan IDs. Loading unvalidated batches directly into production corrupts downstream finance and revenue reporting.

### Architecture & Controls
Built a 4-table control and staging architecture orchestrated by `sp_Run_ETL_Batch_Pipeline`:

| Table | Role |
|---|---|
| `ETL_Staging_Sales` | Landing zone for raw incoming daily batches before validation |
| `Target_Fact_Sales` | Production fact table protected by `UNIQUE` constraints and computed `Line_Revenue` |
| `ETL_Batch_Audit_Log` | Tracks batch status (`RUNNING`, `SUCCESS`, `FAILED`), timestamps, row counts, and errors |
| `ETL_DQ_Check_Results` | Granular `PASS` / `FAIL` log for every validation rule per batch |

### Automated DQ Gates & Fault Tolerance
* **5 Pre-Load Checks:** Row count reconciliation, mandatory column `NULL` checks, duplicate invoice detection via CTE (`GROUP BY ... HAVING COUNT(*) > 1`), business rule checks (`Quantity > 0`, `Unit_Price > 0`), and referential integrity (`LEFT JOIN` orphan lookups).
* **Zero Partial Loads:** Target inserts execute inside `BEGIN TRY ... BEGIN TRANSACTION`. Any DQ failure fires `THROW 50001` and triggers `ROLLBACK TRANSACTION`.
* **Verified Test Runs:** Batch 101 (5 clean rows → `SUCCESS`) and Batch 102 (9 rows with 7 seeded defects → `0` loaded, `FAILED` logged with error trace).

---

## Project 2: E-Commerce Sales & Revenue Analytics Database
**File:** [`Ecommerce_Analytics_DB.sql`](./Ecommerce_Analytics_DB.sql)

### Business Problem
Raw e-commerce transaction exports (`541,909` rows from the Kaggle Online Retail dataset) contain unnormalized records, `NULL` customer IDs, inconsistent product descriptions, and negative return quantities that distort revenue reporting.

### Architecture & Engineering Highlights
* **3NF Normalization & Deduplication:** Transformed the flat `[Online Retail]` table into 4 Primary-Key-enforced tables (`Ecomm_Customers`, `Ecomm_Products`, `Ecomm_Orders`, `Ecomm_Order_Items`) using `ROW_NUMBER()` CTEs and return-status tagging (`Completed` vs. `Returned`).
* **Analytical SQL & Reporting Views:**
  * `vw_Monthly_Revenue_Summary` — Tracks monthly orders, active customers, revenue, and Month-over-Month growth % using `LAG()` and `NULLIF()`.
  * `vw_Customer_Value_Analytics` — Calculates Customer Lifetime Value (CLV) and segments buyers into `VIP / Platinum`, `Gold`, and `Standard` tiers.
* **Parameterized Reporting Procedure:** Built `sp_GetSalesByDateRange` with optional `@Country` filtering, accurate `DATETIME` boundary handling (`< DATEADD(DAY, 1, @EndDate)`), and `DENSE_RANK()` product ranking.
* **Query Optimization:** Added covering non-clustered indexes (`INCLUDE`) on `Ecomm_Orders` and `Ecomm_Order_Items` and benchmarked execution with `SET STATISTICS IO, TIME ON`.
