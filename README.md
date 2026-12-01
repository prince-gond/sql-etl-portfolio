# SQL Server & ETL Engineering Portfolio

End-to-end **T-SQL & ETL Engineering** projects built in Microsoft SQL Server (SSMS), demonstrating production-style data modeling, automated Data Quality (DQ) gates, audit logging, and ACID transaction control.

**Tech Stack:** Microsoft SQL Server (T-SQL) · SQL Server Management Studio (SSMS) · Git & GitHub

---

## Featured Project: Automated ETL & Data Quality Validation Framework
**File:** [`SQL_ETL_FRAMEWORK.sql`](./SQL_ETL_FRAMEWORK.sql)

### Business Problem
Raw daily vendor feeds frequently arrive with missing keys, duplicate invoices, negative quantities, or orphan IDs. Loading unvalidated batches directly into production corrupts downstream finance and revenue reporting.

### Architecture
Built a 4-table control and staging architecture orchestrated by a single stored procedure (`sp_Run_ETL_Batch_Pipeline`):

| Table | Role |
|---|---|
| `ETL_Staging_Sales` | Landing zone for raw incoming daily batches before validation |
| `Target_Fact_Sales` | Production fact table protected by `UNIQUE` constraints and computed `Line_Revenue` |
| `ETL_Batch_Audit_Log` | Tracks batch status (`RUNNING`, `SUCCESS`, `FAILED`), timestamps, row counts, and error messages |
| `ETL_DQ_Check_Results` | Granular `PASS` / `FAIL` log for every validation rule per batch |

### Automated Data Quality (DQ) Gates
Every batch must pass **5 automated checks** before touching production:
1. **Row Count Reconciliation:** Compares expected source row count against actual staging rows.
2. **Mandatory Column NULL Check:** Flags missing `InvoiceNo`, `Customer_ID`, `Product_Code`, `Quantity`, or `Unit_Price`.
3. **Duplicate Invoice Detection:** Uses a CTE with `GROUP BY ... HAVING COUNT(*) > 1` to isolate duplicate invoices.
4. **Business Rule Validation:** Blocks zero or negative quantities and unit prices.
5. **Referential Integrity (Orphan Lookup):** Uses `LEFT JOIN` against master tables (`Ecomm_Customers`, `Ecomm_Products`) to catch unknown IDs.

### Fault Tolerance & Verification
* **Zero Partial Loads:** Target inserts run inside a `BEGIN TRY ... BEGIN TRANSACTION` block. If any DQ rule fails, a custom `THROW 50001` error fires and triggers `ROLLBACK TRANSACTION`, keeping `Target_Fact_Sales` 100% clean.
* **End-to-End Test Batches:**
  * **Batch 101 (Clean — 5 rows):** Passed all 5 DQ checks; loaded 5 rows into `Target_Fact_Sales` and logged `SUCCESS`.
  * **Batch 102 (Dirty — 9 rows with 7 seeded defects):** Caught NULLs, duplicates, invalid pricing, and orphan keys; aborted load (`0` rows inserted) and logged `FAILED` with the exact error trace.
