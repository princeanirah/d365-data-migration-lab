# Reconciliation workpaper

**Migration:** legacy services company to Dynamics 365 Project Operations (Dataverse)
**Load date:** 2026-08-03
**In scope:** customers and projects
**Prepared by:** Prince Anirah (personal lab, so there is no second reviewer)

## 1. Is every source row accounted for?

Query: `sql/reconcile_source.sql`, run on SQL Server.

| Table | Source | Clean | Rejected | Result |
|---|---|---|---|---|
| Customers | 45 | 42 | 3 | Balanced |
| Projects | 34 | 31 | 3 | Balanced |
| Project tasks | 104 | 102 | 2 | Balanced |
| Time entries | 204 | 202 | 2 | Balanced |

## 2. Did every clean row arrive?

Query: `sql/reconcile_target.sql`, run on the Dataverse SQL endpoint.

| Table | Clean | Loaded | Difference | Result |
|---|---|---|---|---|
| Account | 42 | 42 | 0 | Reconciled |
| msdyn_project | 31 | 31 | 0 | Reconciled |
| msdyn_projecttask | 102 | 0 | 102 | Not loaded in this run |
| msdyn_timeentry | 202 | 0 | 202 | Not loaded in this run |

## 3. Are the links right?

Nine projects belong to customers that share a name with another customer. The loader resolved every project by legacy CustomerID, so the shared names could not cause a wrong link.

## 4. Rejected rows

| Table | Key | Reason |
|---|---|---|
| Customers | C0006 | Same tax ID as C0041; merged into it |
| Customers | C0042 | No name |
| Customers | C0045 | Invalid state code |
| Projects | P00001 (later start date) | Duplicate project ID |
| Projects | P00031 | Customer does not exist |
| Projects | P00032 | Ends before it starts |
| Project tasks | T000103 | Project does not exist |
| Project tasks | T000104 | Negative planned hours |
| Time entries | E000203 | Billable with a zero rate |
| Time entries | E000204 | Dated in the future |

**Open risk on P00001.** The two rows are different projects that share an ID, not two copies of one project. The rule kept the one that started first, so any task or time entry logged against P00001 now follows that project. Someone who knows the work would need to say which project each one belongs to before those tables are loaded.

In a real migration the business would review this list before cutover. Here the rules in the issue log decided each one.
