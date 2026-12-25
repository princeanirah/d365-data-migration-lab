"""
Stage 3a export - dump the CLEAN tables to import-ready CSVs.

Reads clean.customers / clean.projects / clean.project_tasks / clean.time_entries
and rej.records from the local OpCoMigrationLab database and writes headered CSVs
to ./clean_output/. These CSVs are what you import into Dataverse in Stage 3b.

The internal _rid column is dropped on export.

Requires: pyodbc  ->  pip install pyodbc
Auth: Windows (Trusted_Connection). Change SERVER below if not a default instance.
"""

import csv
import os
import sys

try:
    import pyodbc
except ImportError:
    sys.exit("pyodbc not installed. Run:  pip install pyodbc")

SERVER = "localhost"          # e.g. "localhost\\SQLEXPRESS" for a named instance
DATABASE = "OpCoMigrationLab"

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, "clean_output")
os.makedirs(OUT, exist_ok=True)

EXPORTS = {
    "clean_customers.csv":     "SELECT * FROM clean.customers",
    "clean_projects.csv":      "SELECT * FROM clean.projects",
    "clean_project_tasks.csv": "SELECT * FROM clean.project_tasks",
    "clean_time_entries.csv":  "SELECT * FROM clean.time_entries",
    "rejects.csv":             "SELECT SourceTable, KeyValue, Reason FROM rej.records ORDER BY SourceTable, KeyValue",
}


def get_connection():
    drivers = [d for d in pyodbc.drivers() if "SQL Server" in d]
    driver = drivers[-1] if drivers else "SQL Server"
    conn_str = (
        f"DRIVER={{{driver}}};SERVER={SERVER};DATABASE={DATABASE};"
        "Trusted_Connection=yes;TrustServerCertificate=yes"
    )
    print(f"Connecting with driver: {driver}")
    return pyodbc.connect(conn_str)


def export(cur, filename, query):
    cur.execute(query)
    cols = [c[0] for c in cur.description]
    drop = {"_rid"}
    keep_idx = [i for i, c in enumerate(cols) if c not in drop]
    header = [cols[i] for i in keep_idx]
    path = os.path.join(OUT, filename)
    n = 0
    with open(path, "w", newline="", encoding="utf-8") as f:
        w = csv.writer(f, lineterminator="\n")
        w.writerow(header)
        for row in cur.fetchall():
            w.writerow([row[i] for i in keep_idx])
            n += 1
    print(f"  {filename:26} {n:4} rows -> {path}")


def main():
    with get_connection() as conn:
        cur = conn.cursor()
        print("Exporting clean tables ->", OUT)
        for fn, q in EXPORTS.items():
            export(cur, fn, q)
    print("Done.")


if __name__ == "__main__":
    main()
