# Dataverse load runbook

Load order matters because children need their parents: **Account, then Project, then Project Task, then Time Entry.** Check the environment name before every import.

## 1. Customers to Account (expect 42)

Tool: the maker portal importer at make.powerapps.com, under Tables > Account > Import. Run `convert_to_xlsx.py` first if you use "Import data from Excel".

| File column | Account field |
|---|---|
| CustomerID | External account ID (`msdyn_externalaccountid`) |
| CustomerName | Account Name |
| Email | Email |
| Phone | Main Phone |
| AddressLine1, City, State, PostalCode, Country | Address 1 fields |
| CreditLimit | Credit Limit |
| TaxID, Status, CreatedDate | Not mapped |

The legacy CustomerID is the important one. The project load and the reconciliation both depend on it.

**Check:** 42 accounts with an external account ID.

## 2. Projects to msdyn_project (expect 31)

Tool: `load_dataverse_projects.py`, not the importer. The importer links customers by name, and six names are duplicated.

In PowerShell, from this folder:

```powershell
$env:DATAVERSE_URL = "https://yourorg.crm.dynamics.com"
python -u load_dataverse_projects.py
```

Sign in with the code it prints. It reads the accounts, matches each legacy CustomerID to its record, creates the projects, and saves `project_id_map.json` for the task load. Projects that already exist are skipped, so it is safe to run again.

**Check:** created 31, failed 0.

## 3. Tasks (102) and time entries (202)

Not loaded. The files are ready in `clean_output`. Use the same approach: resolve each parent by its legacy ID, starting from `project_id_map.json`. Confirm the target field names first.

## Load log

| File | Target | Submitted | Loaded | Failed | Method | Date |
|---|---|---|---|---|---|---|
| clean_customers.csv | Account | 42 | 42 | 0 | Import from Excel | 2026-08-03 |
| clean_projects.csv | msdyn_project | 31 | 31 | 0 | Web API, linked by legacy ID | 2026-08-03 |
| clean_project_tasks.csv | msdyn_projecttask | 0 | | | Not run | |
| clean_time_entries.csv | msdyn_timeentry | 0 | | | Not run | |

## If something goes wrong

| Problem | What to do |
|---|---|
| "No account for CustomerID" | The account import is incomplete or the external ID was not mapped. Fix that first, then run again. |
| SQL endpoint times out on first connect | Raise the connection timeout to 90 seconds. |
| Wrong data loaded | Delete projects first, then accounts, and rerun in order. |
