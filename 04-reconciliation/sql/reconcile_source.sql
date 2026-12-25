/* =====================================================================
   Stage 4 - SOURCE-SIDE reconciliation
   WHERE TO RUN: SSMS, connected to your LOCAL server, database OpCoMigrationLab.
   Produces source vs clean vs rejected counts. source_rows must equal
   clean_rows + rejected_rows for every entity.
   ===================================================================== */
USE OpCoMigrationLab;
GO

SELECT entity, source_rows, clean_rows, rejected_rows,
       CASE WHEN source_rows = clean_rows + rejected_rows THEN 'BALANCED' ELSE 'MISMATCH' END AS balance
FROM (
    SELECT 'customers' entity,
        (SELECT COUNT(*) FROM stg.customers_raw)  source_rows,
        (SELECT COUNT(*) FROM clean.customers)     clean_rows,
        (SELECT COUNT(*) FROM rej.records WHERE SourceTable='customers') rejected_rows
    UNION ALL SELECT 'projects',
        (SELECT COUNT(*) FROM stg.projects_raw), (SELECT COUNT(*) FROM clean.projects),
        (SELECT COUNT(*) FROM rej.records WHERE SourceTable='projects')
    UNION ALL SELECT 'project_tasks',
        (SELECT COUNT(*) FROM stg.project_tasks_raw), (SELECT COUNT(*) FROM clean.project_tasks),
        (SELECT COUNT(*) FROM rej.records WHERE SourceTable='project_tasks')
    UNION ALL SELECT 'time_entries',
        (SELECT COUNT(*) FROM stg.time_entries_raw), (SELECT COUNT(*) FROM clean.time_entries),
        (SELECT COUNT(*) FROM rej.records WHERE SourceTable='time_entries')
) x
ORDER BY entity;
