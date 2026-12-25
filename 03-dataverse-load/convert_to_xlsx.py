"""
Convert the clean_output CSVs to XLSX for the 'Import data from Excel' path
(the Dataflows 'Upload file' option needs a OneDrive license the trial lacks).

Values are written as text exactly as in the CSV so IDs, dates, and leading zeros
are preserved; Dataverse coerces types on import.

Requires: openpyxl  ->  pip install openpyxl
"""

import csv
import os
import sys

try:
    from openpyxl import Workbook
except ImportError:
    sys.exit("openpyxl not installed. Run:  python -m pip install openpyxl")

HERE = os.path.dirname(os.path.abspath(__file__))
SRC = os.path.join(HERE, "clean_output")

FILES = [
    "clean_customers.csv",
    "clean_projects.csv",
    "clean_project_tasks.csv",
    "clean_time_entries.csv",
]

for name in FILES:
    src = os.path.join(SRC, name)
    if not os.path.exists(src):
        print(f"  SKIP (missing): {name}")
        continue
    wb = Workbook()
    ws = wb.active
    ws.title = "Sheet1"
    n = 0
    with open(src, newline="", encoding="utf-8") as f:
        for row in csv.reader(f):
            ws.append(row)  # all cells as text
            n += 1
    out = os.path.join(SRC, name.replace(".csv", ".xlsx"))
    wb.save(out)
    print(f"  {name:26} -> {os.path.basename(out):27} ({n-1} data rows)")

print("Done.")
