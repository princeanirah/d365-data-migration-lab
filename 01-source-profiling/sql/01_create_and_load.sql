/* =====================================================================
   Stage 1 - Create staging schema and load the legacy source CSVs
   Target: local SQL Server (Developer/Express). T-SQL.

   Pattern: land every column as NVARCHAR in a *_raw staging table so that
   dirty data (bad dates, text in numeric fields, blanks) loads WITHOUT
   being rejected. Profiling and cleansing happen after the load - never
   let the source fight the load. This mirrors a real ERP staging layer.

   HOW TO RUN
   1. Open in SSMS. This script uses a sqlcmd variable for the CSV folder.
      In SSMS turn ON SQLCMD Mode:  Query menu -> SQLCMD Mode.
   2. Edit :setvar SrcDir below to your legacy_source folder path.
   3. Execute.

   If BULK INSERT throws "Cannot bulk load / Access is denied", the SQL
   Server service account can't read the file. Easiest fixes:
     - Move legacy_source under C:\LabData\ and grant the service account
       read access, OR
     - Right-click the table in SSMS -> ... -> Import Flat File wizard, OR
     - Use bcp from a command prompt.
   ===================================================================== */

:setvar SrcDir "C:\LabData\legacy_source"

IF DB_ID('OpCoMigrationLab') IS NULL
    CREATE DATABASE OpCoMigrationLab;
GO
USE OpCoMigrationLab;
GO

IF SCHEMA_ID('stg') IS NULL EXEC('CREATE SCHEMA stg;');
GO

/* ---------- drop & recreate raw staging tables ---------- */
DROP TABLE IF EXISTS stg.customers_raw;
DROP TABLE IF EXISTS stg.projects_raw;
DROP TABLE IF EXISTS stg.project_tasks_raw;
DROP TABLE IF EXISTS stg.time_entries_raw;
GO

CREATE TABLE stg.customers_raw (
    CustomerID   NVARCHAR(50), CustomerName NVARCHAR(200), TaxID NVARCHAR(50),
    Email        NVARCHAR(200), Phone NVARCHAR(50), AddressLine1 NVARCHAR(200),
    City         NVARCHAR(100), State NVARCHAR(50), PostalCode NVARCHAR(50),
    Country      NVARCHAR(50), CreditLimit NVARCHAR(50), Status NVARCHAR(50),
    CreatedDate  NVARCHAR(50)
);

CREATE TABLE stg.projects_raw (
    ProjectID    NVARCHAR(50), ProjectName NVARCHAR(200), CustomerID NVARCHAR(50),
    ProjectManager NVARCHAR(200), StartDate NVARCHAR(50), EndDate NVARCHAR(50),
    Budget       NVARCHAR(50), BillingType NVARCHAR(50), Status NVARCHAR(50)
);

CREATE TABLE stg.project_tasks_raw (
    TaskID       NVARCHAR(50), ProjectID NVARCHAR(50), TaskName NVARCHAR(200),
    PlannedHours NVARCHAR(50), ActualHours NVARCHAR(50),
    StartDate    NVARCHAR(50), DueDate NVARCHAR(50)
);

CREATE TABLE stg.time_entries_raw (
    EntryID      NVARCHAR(50), ProjectID NVARCHAR(50), TaskID NVARCHAR(50),
    ResourceName NVARCHAR(200), EntryDate NVARCHAR(50), Hours NVARCHAR(50),
    BillRate     NVARCHAR(50), Billable NVARCHAR(50)
);
GO

/* ---------- bulk load (FORMAT='CSV' handles quoted fields; FIRSTROW=2 skips header) ---------- */
BULK INSERT stg.customers_raw
FROM '$(SrcDir)\legacy_customers.csv'
WITH (FORMAT='CSV', FIRSTROW=2, FIELDTERMINATOR=',', ROWTERMINATOR='0x0a', CODEPAGE='65001');

BULK INSERT stg.projects_raw
FROM '$(SrcDir)\legacy_projects.csv'
WITH (FORMAT='CSV', FIRSTROW=2, FIELDTERMINATOR=',', ROWTERMINATOR='0x0a', CODEPAGE='65001');

BULK INSERT stg.project_tasks_raw
FROM '$(SrcDir)\legacy_project_tasks.csv'
WITH (FORMAT='CSV', FIRSTROW=2, FIELDTERMINATOR=',', ROWTERMINATOR='0x0a', CODEPAGE='65001');

BULK INSERT stg.time_entries_raw
FROM '$(SrcDir)\legacy_time_entries.csv'
WITH (FORMAT='CSV', FIRSTROW=2, FIELDTERMINATOR=',', ROWTERMINATOR='0x0a', CODEPAGE='65001');
GO

/* ---------- sanity: row counts loaded ---------- */
SELECT 'customers_raw'     AS table_name, COUNT(*) AS rows FROM stg.customers_raw
UNION ALL SELECT 'projects_raw',      COUNT(*) FROM stg.projects_raw
UNION ALL SELECT 'project_tasks_raw', COUNT(*) FROM stg.project_tasks_raw
UNION ALL SELECT 'time_entries_raw',  COUNT(*) FROM stg.time_entries_raw;
GO
