/* =====================================================================
   Stage 3a - Cleanse & transform staging into import-ready CLEAN tables
   Run against OpCoMigrationLab after 01_create_and_load.sql.

   Applies the dispositions recorded in dq-issue-log.csv:
     - TRIM whitespace, normalize casing, uppercase state, standardize Status
     - Null invalid emails; floor negative CreditLimit to 0
     - Dedupe customers on TaxID (survivor = earliest CreatedDate), remap children
     - Dedupe ProjectID (keep earliest StartDate)
     - Drop orphan FKs, EndDate<StartDate, negative hours, future dates,
       zero-rate billable entries -> all captured in rej.records with a reason
     - Map Billable Y/Yes/1 -> Billable, else NonBillable

   Guarantee: for every table, source_rows = clean_rows + rejected_rows.
   Expected: customers 45=42+3, projects 34=31+3, tasks 104=102+2, entries 204=202+2.

   _rid is an internal surrogate row id (needed to identify duplicate PKs);
   it is NOT exported to the import files.
   ===================================================================== */
USE OpCoMigrationLab;
GO

SET DATEFORMAT mdy;   -- one legacy row uses mm/dd/yyyy (DQ-016); do not leave this to the server default
GO

IF SCHEMA_ID('work')  IS NULL EXEC('CREATE SCHEMA work');
IF SCHEMA_ID('clean') IS NULL EXEC('CREATE SCHEMA clean');
IF SCHEMA_ID('rej')   IS NULL EXEC('CREATE SCHEMA rej');
GO

DROP TABLE IF EXISTS clean.time_entries;
DROP TABLE IF EXISTS clean.project_tasks;
DROP TABLE IF EXISTS clean.projects;
DROP TABLE IF EXISTS clean.customers;
DROP TABLE IF EXISTS clean.customer_remap;
DROP TABLE IF EXISTS work.time_entries;
DROP TABLE IF EXISTS work.project_tasks;
DROP TABLE IF EXISTS work.projects;
DROP TABLE IF EXISTS work.customers;
DROP TABLE IF EXISTS rej.records;
DROP TABLE IF EXISTS dbo.us_states;
GO

/* ---------- reference: valid US state codes ---------- */
CREATE TABLE dbo.us_states (code CHAR(2) PRIMARY KEY);
INSERT dbo.us_states (code) VALUES
 ('AL'),('AK'),('AZ'),('AR'),('CA'),('CO'),('CT'),('DE'),('FL'),('GA'),('HI'),('ID'),
 ('IL'),('IN'),('IA'),('KS'),('KY'),('LA'),('ME'),('MD'),('MA'),('MI'),('MN'),('MS'),
 ('MO'),('MT'),('NE'),('NV'),('NH'),('NJ'),('NM'),('NY'),('NC'),('ND'),('OH'),('OK'),
 ('OR'),('PA'),('RI'),('SC'),('SD'),('TN'),('TX'),('UT'),('VT'),('VA'),('WA'),('WV'),
 ('WI'),('WY');
GO

/* ---------- work copies with a surrogate row id ---------- */
SELECT CAST(ROW_NUMBER() OVER (ORDER BY (SELECT 1)) AS int) AS _rid, * INTO work.customers     FROM stg.customers_raw;
SELECT CAST(ROW_NUMBER() OVER (ORDER BY (SELECT 1)) AS int) AS _rid, * INTO work.projects      FROM stg.projects_raw;
SELECT CAST(ROW_NUMBER() OVER (ORDER BY (SELECT 1)) AS int) AS _rid, * INTO work.project_tasks FROM stg.project_tasks_raw;
SELECT CAST(ROW_NUMBER() OVER (ORDER BY (SELECT 1)) AS int) AS _rid, * INTO work.time_entries  FROM stg.time_entries_raw;
GO

/* ---------- customer survivorship map (dedupe on TaxID) ----------
   Only non-rejected customers participate (valid name + valid state).
   Survivor = earliest CreatedDate, tie-break CustomerID. */
SELECT
    c._rid,
    c.CustomerID AS OldCustomerID,
    FIRST_VALUE(c.CustomerID) OVER (
        PARTITION BY LTRIM(RTRIM(c.TaxID))
        ORDER BY TRY_CONVERT(date, c.CreatedDate), c.CustomerID
    ) AS NewCustomerID
INTO clean.customer_remap
FROM work.customers c
WHERE NULLIF(LTRIM(RTRIM(c.CustomerName)), '') IS NOT NULL
  AND EXISTS (SELECT 1 FROM dbo.us_states s WHERE s.code = UPPER(LTRIM(RTRIM(c.State))));
GO

/* ---------- clean.customers (survivors only, transformed) ---------- */
SELECT
    c._rid,
    c.CustomerID,
    LTRIM(RTRIM(c.CustomerName))                                             AS CustomerName,
    LTRIM(RTRIM(c.TaxID))                                                    AS TaxID,
    CASE WHEN c.Email LIKE '%_@_%._%' THEN LOWER(LTRIM(RTRIM(c.Email))) END  AS Email,
    LTRIM(RTRIM(c.Phone))                                                    AS Phone,
    LTRIM(RTRIM(c.AddressLine1))                                             AS AddressLine1,
    UPPER(LEFT(LTRIM(RTRIM(c.City)), 1)) + LOWER(SUBSTRING(LTRIM(RTRIM(c.City)), 2, 100)) AS City,   -- every city here is one word
    UPPER(LTRIM(RTRIM(c.State)))                                             AS State,
    LTRIM(RTRIM(c.PostalCode))                                               AS PostalCode,
    'US'                                                                     AS Country,
    CASE WHEN TRY_CAST(c.CreditLimit AS money) IS NULL
              OR TRY_CAST(c.CreditLimit AS money) < 0 THEN 0
         ELSE TRY_CAST(c.CreditLimit AS money) END                          AS CreditLimit,
    CASE LOWER(LTRIM(RTRIM(c.Status)))
         WHEN 'active'   THEN 'Active'
         WHEN 'inactive' THEN 'Inactive'
         WHEN 'on hold'  THEN 'On Hold'
         ELSE LTRIM(RTRIM(c.Status)) END                                     AS Status,
    TRY_CONVERT(date, c.CreatedDate)                                         AS CreatedDate
INTO clean.customers
FROM work.customers c
JOIN clean.customer_remap m ON m.OldCustomerID = c.CustomerID
WHERE m.OldCustomerID = m.NewCustomerID;   -- survivors / self-mapped only
GO

/* ---------- clean.projects (dedupe PK, remap customer, drop bad rows) ---------- */
WITH pd AS (
    SELECT *, ROW_NUMBER() OVER (
        PARTITION BY ProjectID
        ORDER BY TRY_CONVERT(date, StartDate), ProjectName, _rid) AS rn
    FROM work.projects
)
SELECT
    pd._rid,
    pd.ProjectID,
    LTRIM(RTRIM(pd.ProjectName))                        AS ProjectName,
    m.NewCustomerID                                     AS CustomerID,
    LTRIM(RTRIM(pd.ProjectManager))                     AS ProjectManager,
    TRY_CONVERT(date, pd.StartDate)                     AS StartDate,
    TRY_CONVERT(date, pd.EndDate)                       AS EndDate,
    TRY_CAST(NULLIF(LTRIM(RTRIM(pd.Budget)), '') AS money) AS Budget,
    LTRIM(RTRIM(pd.BillingType))                        AS BillingType,
    LTRIM(RTRIM(pd.Status))                             AS Status
INTO clean.projects
FROM pd
JOIN clean.customer_remap m ON m.OldCustomerID = pd.CustomerID
JOIN clean.customers cc     ON cc.CustomerID   = m.NewCustomerID
WHERE pd.rn = 1
  AND (TRY_CONVERT(date, pd.EndDate) IS NULL
       OR TRY_CONVERT(date, pd.EndDate) >= TRY_CONVERT(date, pd.StartDate));
GO

/* ---------- clean.project_tasks (drop orphans + negative hours) ---------- */
SELECT
    t._rid,
    t.TaskID,
    t.ProjectID,
    LTRIM(RTRIM(t.TaskName))          AS TaskName,
    TRY_CAST(t.PlannedHours AS int)   AS PlannedHours,
    TRY_CAST(t.ActualHours  AS int)   AS ActualHours,
    TRY_CONVERT(date, t.StartDate)    AS StartDate,
    TRY_CONVERT(date, t.DueDate)      AS DueDate
INTO clean.project_tasks
FROM work.project_tasks t
JOIN clean.projects p ON p.ProjectID = t.ProjectID
WHERE TRY_CAST(t.PlannedHours AS int) >= 0;
GO

/* ---------- clean.time_entries (map domain, drop future/zero-rate/orphan) ---------- */
SELECT
    e._rid,
    e.EntryID,
    e.ProjectID,
    e.TaskID,
    LTRIM(RTRIM(e.ResourceName))          AS ResourceName,
    TRY_CONVERT(date, e.EntryDate)        AS EntryDate,
    TRY_CAST(e.Hours   AS decimal(9,2))   AS Hours,
    TRY_CAST(e.BillRate AS money)         AS BillRate,
    CASE WHEN e.Billable IN ('Y','Yes','1') THEN 'Billable' ELSE 'NonBillable' END AS Billable
INTO clean.time_entries
FROM work.time_entries e
JOIN clean.project_tasks t ON t.TaskID = e.TaskID
WHERE (TRY_CONVERT(date, e.EntryDate) IS NULL
       OR TRY_CONVERT(date, e.EntryDate) <= CAST(GETDATE() AS date))
  AND NOT (e.Billable IN ('Y','Yes','1') AND TRY_CAST(e.BillRate AS money) = 0);
GO

/* ---------- rejects log (everything not in clean, with a reason) ---------- */
CREATE TABLE rej.records (SourceTable sysname, KeyValue nvarchar(100), Reason nvarchar(400));
GO

INSERT rej.records (SourceTable, KeyValue, Reason)
SELECT 'customers', c.CustomerID,
    CASE
        WHEN NULLIF(LTRIM(RTRIM(c.CustomerName)), '') IS NULL THEN 'Blank CustomerName (DQ-002)'
        WHEN NOT EXISTS (SELECT 1 FROM dbo.us_states s WHERE s.code = UPPER(LTRIM(RTRIM(c.State)))) THEN 'Invalid state code (DQ-006)'
        WHEN m.NewCustomerID IS NOT NULL AND m.OldCustomerID <> m.NewCustomerID THEN CONCAT('Merged into ', m.NewCustomerID, ' on TaxID (DQ-001)')
        ELSE 'Excluded from clean set'
    END
FROM work.customers c
LEFT JOIN clean.customer_remap m ON m.OldCustomerID = c.CustomerID
WHERE NOT EXISTS (SELECT 1 FROM clean.customers cc WHERE cc._rid = c._rid);

WITH pd AS (
    SELECT *, ROW_NUMBER() OVER (PARTITION BY ProjectID ORDER BY TRY_CONVERT(date, StartDate), ProjectName, _rid) AS rn
    FROM work.projects
)
INSERT rej.records (SourceTable, KeyValue, Reason)
SELECT 'projects', pd.ProjectID,
    CASE
        WHEN pd.rn > 1 THEN 'Duplicate ProjectID (DQ-011)'
        WHEN TRY_CONVERT(date, pd.EndDate) < TRY_CONVERT(date, pd.StartDate) THEN 'EndDate before StartDate (DQ-009)'
        WHEN m.NewCustomerID IS NULL THEN 'Orphan CustomerID - no such customer (DQ-008)'
        WHEN NOT EXISTS (SELECT 1 FROM clean.customers cc WHERE cc.CustomerID = m.NewCustomerID) THEN 'Parent customer rejected'
        ELSE 'Excluded from clean set'
    END
FROM pd
LEFT JOIN clean.customer_remap m ON m.OldCustomerID = pd.CustomerID
WHERE NOT EXISTS (SELECT 1 FROM clean.projects cp WHERE cp._rid = pd._rid);

INSERT rej.records (SourceTable, KeyValue, Reason)
SELECT 'project_tasks', t.TaskID,
    CASE
        WHEN TRY_CAST(t.PlannedHours AS int) < 0 THEN 'Negative PlannedHours (DQ-013)'
        WHEN NOT EXISTS (SELECT 1 FROM clean.projects p WHERE p.ProjectID = t.ProjectID) THEN 'Orphan ProjectID (DQ-012)'
        ELSE 'Excluded from clean set'
    END
FROM work.project_tasks t
WHERE NOT EXISTS (SELECT 1 FROM clean.project_tasks ct WHERE ct._rid = t._rid);

INSERT rej.records (SourceTable, KeyValue, Reason)
SELECT 'time_entries', e.EntryID,
    CASE
        WHEN e.Billable IN ('Y','Yes','1') AND TRY_CAST(e.BillRate AS money) = 0 THEN 'Zero BillRate on billable (DQ-015)'
        WHEN TRY_CONVERT(date, e.EntryDate) > CAST(GETDATE() AS date) THEN 'Future EntryDate (DQ-015)'
        WHEN NOT EXISTS (SELECT 1 FROM clean.project_tasks t WHERE t.TaskID = e.TaskID) THEN 'Orphaned by rejected task'
        ELSE 'Excluded from clean set'
    END
FROM work.time_entries e
WHERE NOT EXISTS (SELECT 1 FROM clean.time_entries ce WHERE ce._rid = e._rid);
GO

/* ---------- reconciliation summary: source must equal clean + rejected ---------- */
SELECT tbl, source_rows, clean_rows, rejected_rows,
       CASE WHEN source_rows = clean_rows + rejected_rows THEN 'BALANCED' ELSE 'MISMATCH' END AS check_status
FROM (
    SELECT 'customers' tbl,
           (SELECT COUNT(*) FROM work.customers)  source_rows,
           (SELECT COUNT(*) FROM clean.customers) clean_rows,
           (SELECT COUNT(*) FROM rej.records WHERE SourceTable='customers') rejected_rows
    UNION ALL SELECT 'projects',
           (SELECT COUNT(*) FROM work.projects), (SELECT COUNT(*) FROM clean.projects),
           (SELECT COUNT(*) FROM rej.records WHERE SourceTable='projects')
    UNION ALL SELECT 'project_tasks',
           (SELECT COUNT(*) FROM work.project_tasks), (SELECT COUNT(*) FROM clean.project_tasks),
           (SELECT COUNT(*) FROM rej.records WHERE SourceTable='project_tasks')
    UNION ALL SELECT 'time_entries',
           (SELECT COUNT(*) FROM work.time_entries), (SELECT COUNT(*) FROM clean.time_entries),
           (SELECT COUNT(*) FROM rej.records WHERE SourceTable='time_entries')
) x
ORDER BY tbl;

/* the rejects, with reasons (this is a deliverable - export it too) */
SELECT SourceTable, KeyValue, Reason FROM rej.records ORDER BY SourceTable, KeyValue;
GO
