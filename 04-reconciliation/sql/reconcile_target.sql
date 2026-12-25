/* =====================================================================
   Stage 4 - TARGET-SIDE reconciliation
   WHERE TO RUN: SSMS, connected to the Dataverse SQL (TDS) endpoint,
   e.g. yourorg.crm.dynamics.com, Microsoft Entra sign-in with MFA. Read only.
   ===================================================================== */

-- 1. Rows that arrived. Compare with clean_rows from reconcile_source.sql.
SELECT 'Account' AS target_table, COUNT(*) AS loaded_rows
FROM account WHERE msdyn_externalaccountid IS NOT NULL
UNION ALL
SELECT 'msdyn_project', COUNT(*) FROM msdyn_project;

-- 2. Which customer each project is linked to. Compare the legacy ID with clean_projects.csv.
SELECT p.msdyn_subject AS project, a.msdyn_externalaccountid AS legacy_customer_id, a.name AS customer
FROM msdyn_project p
JOIN account a ON a.accountid = p.msdyn_customer
ORDER BY p.msdyn_subject;
