# Reconciliation workpaper

**Migration:** legacy services company to Dynamics 365 Project Operations (Dataverse)
**Load date:** 2026-08-03
**In scope:** customers and projects
**Prepared by:** Prince Anirah (personal lab, so there is no second reviewer)

## 1. Is every source row accounted for?

Query: `sql/reconcile_source.sql`, run on SQL Server.

| Table | Rows |
|---|---|
| **Customers** | 45 = 42 clean + 3 rejected<br>Balanced |
| **Projects** | 34 = 31 clean + 3 rejected<br>Balanced |
| **Project tasks** | 104 = 102 clean + 2 rejected<br>Balanced |
| **Time entries** | 204 = 202 clean + 2 rejected<br>Balanced |

## 2. Did every clean row arrive?

Query: `sql/reconcile_target.sql`, run on the Dataverse SQL endpoint.

| Table | Result |
|---|---|
| **Account** | 42 clean, 42 loaded, difference 0<br>Reconciled |
| **Project** | 31 clean, 31 loaded, difference 0<br>Reconciled |
| **Project task** | 102 clean, 0 loaded, difference 102<br>Not loaded in this run |
| **Time entry** | 202 clean, 0 loaded, difference 202<br>Not loaded in this run |

## 3. Are the links right?

Nine projects belong to customers that share a name with another customer. The loader resolved every project by legacy CustomerID, so the shared names could not cause a wrong link.

## 4. Rejected rows

| Rejected row | Reason |
|---|---|
| **C0006**<br>Customers | Same tax ID as C0041; merged into it |
| **C0042**<br>Customers | No name |
| **C0045**<br>Customers | Invalid state code |
| **P00001 (later start date)**<br>Projects | Duplicate project ID |
| **P00031**<br>Projects | Customer does not exist |
| **P00032**<br>Projects | Ends before it starts |
| **T000103**<br>Project tasks | Project does not exist |
| **T000104**<br>Project tasks | Negative planned hours |
| **E000203**<br>Time entries | Billable with a zero rate |
| **E000204**<br>Time entries | Dated in the future |

**Open risk on P00001.** The two rows are different projects that share an ID, not two copies of one project. The rule kept the one that started first, so any task or time entry logged against P00001 now follows that project. Someone who knows the work would need to say which project each one belongs to before those tables are loaded.

In a real migration the business would review this list before cutover. Here the rules in the issue log decided each one.
