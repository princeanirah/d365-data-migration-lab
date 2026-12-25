# Dynamics 365 data migration lab

What it takes to move a services company off its old system and into Dataverse, the database behind Dynamics 365 Project Operations. It covers the whole path: profile the source, log the defects, map the fields, cleanse, load, and prove nothing went missing.

The migration steps are the real ones. The company, the people, and the numbers are made up by a script in this repo.

## Results

| Table | What happened to every row |
|---|---|
| **Customers** | 45 in: 42 clean, 3 rejected<br>42 loaded to Dataverse, 0 failed |
| **Projects** | 34 in: 31 clean, 3 rejected<br>31 loaded to Dataverse, 0 failed |
| **Project tasks** | 104 in: 102 clean, 2 rejected<br>Not loaded |
| **Time entries** | 204 in: 202 clean, 2 rejected<br>Not loaded |

Every source row is either clean or rejected with a written reason. The load ran on August 3, 2026 in a trial environment that has since expired.

## How it works

1. **Legacy files.** The old system's data, as CSV files.
2. **SQL Server staging.** Everything loads as text, then gets profiled and written up in an issue log.
3. **Cleansed tables.** Good rows go on. Bad rows go to a rejects table with a reason.
4. **Dataverse.** The clean rows load here.
5. **Reconciliation.** SQL counts both sides and checks that they agree.

What is in each folder:

- `01-source-profiling`: script that generates the legacy data with 14 planted defects, staging load, profiling queries, issue log
- `02-mapping`: field-by-field map from legacy to Dataverse, with the Finance and Operations data entity noted where one applies
- `03-dataverse-load`: cleansing SQL, exported clean files, load runbook, Web API loader
- `04-reconciliation`: count and link checks for both sides, and the reconciliation workpaper

## Decisions worth explaining

**Load everything as text first.** A bad date or a blank amount should land in staging where it can be counted, not stop the load. Types are applied during cleansing, and anything that fails gets a reason.

**Never match customers by name.** Six customer names appear twice, and 9 of the 31 projects belong to one of them. The import wizard resolves links by name, so it could have attached those projects to the wrong customer. I loaded projects through the Dataverse Web API instead and resolved each customer by its legacy ID.

**Reconcile against the live target.** Dataverse has a read-only SQL endpoint, so both sides were checked with queries from SQL Server Management Studio.

**A date that converts is not always a correct date.** One project stored `03/15/2022` while every other row used `2022-03-15`. SQL Server converts both without an error, but it would read `03/04/2022` differently depending on a session setting. The cleansing script now sets the date order explicitly.

## Run it

Needs SQL Server 2017 or later, Python 3, and SQL Server Management Studio. The Dataverse steps also need an environment with Project Operations.

1. `pip install -r requirements.txt`
2. `python 01-source-profiling/generate_legacy_data.py`
3. Copy `legacy_source` to `C:\LabData\legacy_source`, or change the path at the top of `01_create_and_load.sql`. Turn on SQLCMD Mode and run it.
4. Run `02_profiling.sql`, then `03_cleanse.sql`. The last result should read BALANCED on all four tables.
5. `python 03-dataverse-load/export_clean.py`
6. Follow `03-dataverse-load/import-runbook.md` to load customers and projects.
7. Run both scripts in `04-reconciliation/sql` and compare the counts.

## What is not done

- Tasks and time entries are cleansed and ready, but were not loaded.
- Projects were loaded with their name and customer link. Dates, budget, billing type, and project manager are mapped only.
- Two different legacy projects share the ID P00001. One was kept by rule, and the tasks logged against that ID need a business decision before they are loaded.
- The Finance and Operations entities in the mapping are a paper exercise. Nothing was loaded into a Finance environment.

## Changed after the August run

A review in December 2026 logged the mixed date format as its own issue (DQ-016), fixed the casing on one city name, kept the loader's ID map when it runs twice, and moved sample email addresses to a reserved test domain. The SQL steps were rerun from scratch afterward and gave the same counts. The loader change was tested against a stand-in service, not a live environment.

## Why I built this

Migrations usually go wrong quietly. The load finishes, the screen says success, and three weeks later finance finds a project billed to the wrong customer.

Whoever runs the ERP doesn't have to write every script, but they do have to ask the right questions before signing off. Is every row accounted for? Who decided what got rejected, and why? Does the new system agree with the old one? This lab answers each one with evidence.

This is a real process that companies go through. I ran it in my own lab, with a made-up company and made-up data, so nothing here comes from an employer or a client.

## Who did what

I decided what to build, set up the trial environment, ran the SQL and the loads, and checked the results against the source. The decisions and the troubleshooting are mine, and I stand behind the work. Claude, an AI tool, helped me draft the scripts and documents.

Prince Anirah
