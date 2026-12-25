/* =====================================================================
   Stage 1 - Source data profiling & data-quality detection
   Run against OpCoMigrationLab after 01_create_and_load.sql.

   Each query block below finds one class of defect. As you confirm each
   finding, log it in ..\dq-issue-log.csv. The 14 seeded issues are listed in
   generate_legacy_data.py (DQ_ISSUES).
   ===================================================================== */
USE OpCoMigrationLab;
GO

/* ---------------------------------------------------------------
   0. Baseline profile: row counts, distinct keys, null rates
   --------------------------------------------------------------- */
SELECT 'customers' src, COUNT(*) total_rows,
       COUNT(DISTINCT CustomerID) distinct_ids,
       SUM(CASE WHEN NULLIF(LTRIM(RTRIM(CustomerName)),'') IS NULL THEN 1 ELSE 0 END) blank_name,
       SUM(CASE WHEN NULLIF(LTRIM(RTRIM(Email)),'')        IS NULL THEN 1 ELSE 0 END) blank_email
FROM stg.customers_raw;

/* Column null / blank rate scan for customers (repeat pattern per table) */
SELECT
  SUM(CASE WHEN NULLIF(LTRIM(RTRIM(TaxID)),'')       IS NULL THEN 1 ELSE 0 END) AS null_taxid,
  SUM(CASE WHEN NULLIF(LTRIM(RTRIM(State)),'')       IS NULL THEN 1 ELSE 0 END) AS null_state,
  SUM(CASE WHEN NULLIF(LTRIM(RTRIM(CreditLimit)),'') IS NULL THEN 1 ELSE 0 END) AS null_credit
FROM stg.customers_raw;
GO

/* ---------------------------------------------------------------
   1. Duplicate primary keys (should be unique per source)
   --------------------------------------------------------------- */
SELECT CustomerID, COUNT(*) n FROM stg.customers_raw GROUP BY CustomerID HAVING COUNT(*) > 1;
SELECT ProjectID,  COUNT(*) n FROM stg.projects_raw  GROUP BY ProjectID  HAVING COUNT(*) > 1;  -- issue (i)
GO

/* ---------------------------------------------------------------
   2. Duplicate by NATURAL key (same entity, different surrogate id)
      TaxID should identify one legal customer.
   --------------------------------------------------------------- */
SELECT TaxID, COUNT(*) n, STRING_AGG(CustomerID, ', ') ids
FROM stg.customers_raw
WHERE NULLIF(LTRIM(RTRIM(TaxID)),'') IS NOT NULL
GROUP BY TaxID HAVING COUNT(*) > 1;                                                            -- issue (a)
GO

/* ---------------------------------------------------------------
   3. Referential integrity - orphan foreign keys
   --------------------------------------------------------------- */
-- projects pointing at a customer that does not exist
SELECT p.ProjectID, p.CustomerID
FROM stg.projects_raw p
LEFT JOIN stg.customers_raw c ON c.CustomerID = p.CustomerID
WHERE c.CustomerID IS NULL;                                                                    -- issue (f)

-- tasks pointing at a project that does not exist
SELECT t.TaskID, t.ProjectID
FROM stg.project_tasks_raw t
LEFT JOIN stg.projects_raw p ON p.ProjectID = t.ProjectID
WHERE p.ProjectID IS NULL;                                                                     -- issue (j)
GO

/* ---------------------------------------------------------------
   4. Type / domain validation using TRY_CONVERT & TRY_CAST
      (bad values return NULL instead of erroring)
   --------------------------------------------------------------- */
-- non-parseable or impossible dates
SELECT ProjectID, StartDate, EndDate
FROM stg.projects_raw
WHERE TRY_CONVERT(date, StartDate) IS NULL
   OR TRY_CONVERT(date, EndDate)   IS NULL;                                                    -- issue (h)

-- dates that parse but are not ISO yyyy-mm-dd. TRY_CONVERT accepts 03/15/2022 without
-- complaint, and how it reads 03/04/2022 depends on the session DATEFORMAT.
SELECT ProjectID, StartDate, EndDate
FROM stg.projects_raw
WHERE StartDate NOT LIKE '[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]'
   OR EndDate   NOT LIKE '[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]';                         -- issue (h)

-- end date before start date
SELECT ProjectID, StartDate, EndDate
FROM stg.projects_raw
WHERE TRY_CONVERT(date, EndDate) < TRY_CONVERT(date, StartDate);                               -- issue (g)

-- future-dated records
SELECT CustomerID, CreatedDate FROM stg.customers_raw
WHERE TRY_CONVERT(date, CreatedDate) > GETDATE();                                              -- issue (e)
SELECT EntryID, EntryDate FROM stg.time_entries_raw
WHERE TRY_CONVERT(date, EntryDate) > GETDATE();                                               -- issue (n)

-- numeric fields that won't cast, or violate business rules
SELECT CustomerID, CreditLimit FROM stg.customers_raw
WHERE TRY_CAST(CreditLimit AS money) IS NULL OR TRY_CAST(CreditLimit AS money) < 0;            -- issue (d)
SELECT ProjectID, Budget FROM stg.projects_raw
WHERE NULLIF(LTRIM(RTRIM(Budget)),'') IS NULL OR TRY_CAST(Budget AS money) IS NULL;            -- issue (h)
SELECT TaskID, PlannedHours FROM stg.project_tasks_raw
WHERE TRY_CAST(PlannedHours AS int) < 0;                                                       -- issue (k)
GO

/* ---------------------------------------------------------------
   5. Format / pattern validation
   --------------------------------------------------------------- */
-- crude email shape check
SELECT CustomerID, Email FROM stg.customers_raw
WHERE Email NOT LIKE '%_@_%._%';                                                              -- issue (d)

-- invalid US state code (not in the 2-letter allow-list)
SELECT CustomerID, State FROM stg.customers_raw
WHERE UPPER(LTRIM(RTRIM(State))) NOT IN
  ('AL','AK','AZ','AR','CA','CO','CT','DE','FL','GA','HI','ID','IL','IN','IA','KS','KY','LA',
   'ME','MD','MA','MI','MN','MS','MO','MT','NE','NV','NH','NJ','NM','NY','NC','ND','OH','OK',
   'OR','PA','RI','SC','SD','TN','TX','UT','VT','VA','WA','WV','WI','WY');                     -- issue (e)
GO

/* ---------------------------------------------------------------
   6. Whitespace / casing hygiene (will break exact-match joins)
   --------------------------------------------------------------- */
SELECT CustomerID, CustomerName, State, Status
FROM stg.customers_raw
WHERE CustomerName <> LTRIM(RTRIM(CustomerName))
   OR State        <> LTRIM(RTRIM(State))
   OR Status       COLLATE Latin1_General_CS_AS <> 'Active'  -- case-sensitive compare finds 'active'
      AND Status COLLATE Latin1_General_CS_AS <> 'Inactive'
      AND Status COLLATE Latin1_General_CS_AS <> 'On Hold';                                    -- issue (c)
GO

/* ---------------------------------------------------------------
   7. Inconsistent domain values (Billable should be one code set)
   --------------------------------------------------------------- */
SELECT Billable, COUNT(*) n FROM stg.time_entries_raw GROUP BY Billable ORDER BY n DESC;       -- issues (l),(m)

-- zero bill rate on a billable entry
SELECT EntryID, Billable, BillRate FROM stg.time_entries_raw
WHERE Billable IN ('Y','Yes','1') AND TRY_CAST(BillRate AS money) = 0;                          -- issue (n)
GO
