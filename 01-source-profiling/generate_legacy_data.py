"""
Generate a synthetic "legacy OpCo" dataset for the D365 migration lab.

Produces four CSVs under ./legacy_source/ that model a small project-based
services company being migrated into D365 Project Operations / Dataverse
(with F&O data-entity equivalents documented in the mapping workbook).

The data has INTENTIONAL quality issues seeded in known places so that the
Stage 1 profiling queries have real defects to catch. Each injected issue is
listed in DQ_ISSUES at the bottom, so detection can be checked against it.

Deterministic: same seed -> same files. Re-run any time to reset the source.
"""

import csv
import os
import random
from datetime import date, timedelta

SEED = 42
random.seed(SEED)

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, "legacy_source")
os.makedirs(OUT, exist_ok=True)


def write_csv(name, header, rows):
    path = os.path.join(OUT, name)
    with open(path, "w", newline="", encoding="utf-8") as f:
        w = csv.writer(f, lineterminator="\n")  # unix LF; matches ROWTERMINATOR 0x0a
        w.writerow(header)
        w.writerows(rows)
    print(f"  wrote {name:32} {len(rows):4} rows")


# ---------------------------------------------------------------------------
# Reference pools
# ---------------------------------------------------------------------------
FIRST = ["James", "Maria", "David", "Linda", "Robert", "Patricia", "John",
         "Jennifer", "Michael", "Elizabeth", "William", "Susan", "Ahmed",
         "Wei", "Priya", "Carlos", "Fatima", "Sven", "Olga", "Kenji"]
LAST = ["Smith", "Johnson", "Williams", "Brown", "Jones", "Garcia", "Miller",
        "Davis", "Rodriguez", "Martinez", "Hernandez", "Lopez", "Okafor",
        "Nguyen", "Patel", "Kim", "Haddad", "Larsson", "Ivanov", "Tanaka"]
COMPANY_HEAD = ["Summit", "Cedar", "Harbor", "Vertex", "Ironwood", "Blue Ridge",
                "Northwind", "Pinnacle", "Riverstone", "Cobalt", "Meridian",
                "Granite", "Silverline", "Everest", "Oakwood", "Trellis"]
COMPANY_TAIL = ["Construction", "Logistics", "Engineering", "Holdings",
                "Manufacturing", "Services", "Partners", "Group", "Industries"]
STATES = ["TX", "CA", "NY", "FL", "IL", "WA", "GA", "OH", "NC", "AZ"]
CITIES = ["Irving", "Dallas", "Austin", "Houston", "Phoenix", "Seattle",
          "Atlanta", "Columbus", "Charlotte", "Chicago"]
BILLING = ["Time & Materials", "Fixed Price", "Milestone"]


def company_name():
    return f"{random.choice(COMPANY_HEAD)} {random.choice(COMPANY_TAIL)}"


def person():
    return f"{random.choice(FIRST)} {random.choice(LAST)}"


def rdate(start_year=2019, end_year=2024):
    start = date(start_year, 1, 1)
    end = date(end_year, 12, 31)
    return start + timedelta(days=random.randint(0, (end - start).days))


# ---------------------------------------------------------------------------
# 1. CUSTOMERS  (target: Dataverse Account / F&O CustCustomerV3)
# ---------------------------------------------------------------------------
customers = []
used_tax = {}
for i in range(1, 41):
    cid = f"C{i:04d}"
    name = company_name()
    tax = f"{random.randint(10, 99)}-{random.randint(1000000, 9999999)}"
    email = f"ap@{name.split()[0].lower()}.example"
    phone = f"({random.randint(200, 989)}) {random.randint(200, 999)}-{random.randint(1000, 9999)}"
    st = random.choice(STATES)
    city = random.choice(CITIES)
    credit = random.choice([25000, 50000, 100000, 250000, 500000])
    status = "Active"
    created = rdate().isoformat()
    customers.append([cid, name, tax, email, phone, "100 Main St", city, st,
                      f"{random.randint(10000, 99999)}", "USA", credit, status, created])
    used_tax[tax] = cid

# ---- inject issues ----
# (a) duplicate customer by natural key: same TaxID, different CustomerID
dup_src = customers[5]
customers.append(["C0041", dup_src[1], dup_src[2], dup_src[3], dup_src[4],
                  "100 Main St", dup_src[6], dup_src[7], "75061", "USA",
                  dup_src[10], "Active", rdate().isoformat()])
# (b) blank required field: customer name empty
customers.append(["C0042", "", "55-1234567", "ap@unknown.example", "(214) 555-0100",
                  "5 Elm St", "Irving", "TX", "75062", "USA", 50000, "Active",
                  rdate().isoformat()])
# (c) trailing whitespace + inconsistent casing on state
customers.append(["C0043", "  Lakeside Partners ", "61-2223334", "AP@LAKESIDE.EXAMPLE",
                  "214-555-0199", "9 Oak Ave", "dallas", "tx ", "75201", "USA",
                  100000, "active", rdate().isoformat()])
# (d) invalid email + impossible credit limit (negative)
customers.append(["C0044", "Broken Data LLC", "70-9998887", "not-an-email",
                  "n/a", "1 Bad Rd", "Austin", "TX", "78701", "USA", -5000,
                  "Active", rdate().isoformat()])
# (e) invalid state code
customers.append(["C0045", "Ghost Holdings", "71-1112223", "ap@ghost.example",
                  "(512) 555-0170", "2 Void Ln", "Nowhere", "ZZ", "00000",
                  "USA", 25000, "Inactive", "2030-01-15"])  # + future created date

CUST_HEADER = ["CustomerID", "CustomerName", "TaxID", "Email", "Phone",
               "AddressLine1", "City", "State", "PostalCode", "Country",
               "CreditLimit", "Status", "CreatedDate"]

# ---------------------------------------------------------------------------
# 2. PROJECTS  (target: Dataverse msdyn_project)
# ---------------------------------------------------------------------------
valid_cids = [c[0] for c in customers if c[1].strip()]  # exclude the blank-name row
projects = []
for i in range(1, 31):
    pid = f"P{i:05d}"
    cid = random.choice(valid_cids)
    pm = person()
    start = rdate(2021, 2023)
    end = start + timedelta(days=random.randint(30, 400))
    budget = random.choice([50000, 120000, 250000, 480000, 750000, 1200000])
    billing = random.choice(BILLING)
    status = random.choice(["Active", "Active", "Closed", "On Hold"])
    projects.append([pid, f"{random.choice(COMPANY_HEAD)} Rollout {i}", cid, pm,
                     start.isoformat(), end.isoformat(), budget, billing, status])

# ---- inject issues ----
# (f) orphan project: CustomerID does not exist in customers
projects.append(["P00031", "Orphaned Migration", "C9999", person(),
                 "2022-06-01", "2022-12-01", 90000, "Fixed Price", "Active"])
# (g) end date before start date
projects.append(["P00032", "Time Travel Project", random.choice(valid_cids),
                 person(), "2023-05-01", "2023-01-10", 60000, "Milestone", "Active"])
# (h) inconsistent date format (US m/d/yyyy instead of ISO) + null budget
projects.append(["P00033", "Legacy Format Job", random.choice(valid_cids),
                 person(), "03/15/2022", "11/30/2022", "", "Time & Materials", "Active"])
# (i) duplicate ProjectID (same PID reused)
projects.append(["P00001", "Duplicate Key Project", random.choice(valid_cids),
                 person(), "2023-02-01", "2023-08-01", 75000, "Fixed Price", "Active"])

PROJ_HEADER = ["ProjectID", "ProjectName", "CustomerID", "ProjectManager",
               "StartDate", "EndDate", "Budget", "BillingType", "Status"]

# ---------------------------------------------------------------------------
# 3. PROJECT TASKS  (target: Dataverse msdyn_projecttask)
# ---------------------------------------------------------------------------
valid_pids = [p[0] for p in projects[:30]]  # clean projects only for FK base
tasks = []
tid = 1
for pid in valid_pids:
    for _ in range(random.randint(2, 5)):
        planned = random.choice([20, 40, 80, 120, 160])
        actual = planned + random.choice([-10, 0, 0, 15, 30])
        s = rdate(2022, 2023)
        due = s + timedelta(days=random.randint(5, 60))
        tasks.append([f"T{tid:06d}", pid, random.choice(
            ["Discovery", "Design", "Build", "Test", "Deploy", "Hypercare"]),
            planned, actual, s.isoformat(), due.isoformat()])
        tid += 1

# ---- inject issues ----
# (j) orphan task: ProjectID not in projects
tasks.append([f"T{tid:06d}", "P88888", "Ghost Task", 40, 40,
              "2023-01-01", "2023-02-01"]); tid += 1
# (k) negative hours
tasks.append([f"T{tid:06d}", valid_pids[0], "Bad Hours", -8, 5,
              "2023-01-01", "2023-01-15"]); tid += 1

TASK_HEADER = ["TaskID", "ProjectID", "TaskName", "PlannedHours",
               "ActualHours", "StartDate", "DueDate"]

# ---------------------------------------------------------------------------
# 4. TIME ENTRIES  (target: project actuals / billing)
# ---------------------------------------------------------------------------
entries = []
eid = 1
task_ids = [t[0] for t in tasks[:-2]]  # clean tasks
for _ in range(200):
    t = random.choice(tasks[:-2])
    hours = random.choice([1, 2, 4, 6, 8, 8, 8])
    rate = random.choice([95, 120, 150, 185, 220])
    billable = random.choice(["Y", "Y", "Y", "N"])
    entries.append([f"E{eid:06d}", t[1], t[0], person(),
                    rdate(2022, 2023).isoformat(), hours, rate, billable])
    eid += 1

# ---- inject issues ----
# (l) billable flag with inconsistent domain values
entries.append([f"E{eid:06d}", task_ids[0].__str__() and tasks[0][1], tasks[0][0],
                person(), "2023-04-01", 8, 150, "Yes"]); eid += 1   # "Yes" vs "Y"
entries.append([f"E{eid:06d}", tasks[1][1], tasks[1][0], person(),
                "2023-04-02", 8, 150, "1"]); eid += 1               # "1" vs "Y"
# (m) zero bill rate on a billable entry
entries.append([f"E{eid:06d}", tasks[2][1], tasks[2][0], person(),
                "2023-04-03", 8, 0, "Y"]); eid += 1
# (n) future-dated entry
entries.append([f"E{eid:06d}", tasks[3][1], tasks[3][0], person(),
                "2031-01-01", 8, 150, "Y"]); eid += 1

ENTRY_HEADER = ["EntryID", "ProjectID", "TaskID", "ResourceName",
                "EntryDate", "Hours", "BillRate", "Billable"]

# ---------------------------------------------------------------------------
print("Generating legacy source data ->", OUT)
write_csv("legacy_customers.csv", CUST_HEADER, customers)
write_csv("legacy_projects.csv", PROJ_HEADER, projects)
write_csv("legacy_project_tasks.csv", TASK_HEADER, tasks)
write_csv("legacy_time_entries.csv", ENTRY_HEADER, entries)

DQ_ISSUES = """
Seeded data-quality issues (Stage 1 profiling should find all of these):
  a  customers  duplicate customer by natural key (TaxID) - C0041 dupes C0006
  b  customers  blank required field CustomerName - C0042
  c  customers  trailing whitespace + inconsistent casing (name/state/status) - C0043
  d  customers  invalid email format + negative CreditLimit - C0044
  e  customers  invalid state code 'ZZ' + future CreatedDate - C0045
  f  projects   orphan CustomerID (C9999 not in customers) - P00031
  g  projects   EndDate before StartDate - P00032
  h  projects   inconsistent date format + null Budget - P00033
  i  projects   duplicate ProjectID (P00001 reused)
  j  tasks      orphan ProjectID (P88888 not in projects)
  k  tasks      negative PlannedHours
  l  entries    inconsistent Billable domain ('Yes' vs 'Y')
  m  entries    inconsistent Billable domain ('1' vs 'Y')
  n  entries    zero BillRate on billable entry / future EntryDate
"""
print(DQ_ISSUES)
print("Done.")
