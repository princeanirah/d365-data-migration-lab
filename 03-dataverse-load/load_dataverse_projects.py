"""
Stage 3b (projects) - keyed load of clean_projects.csv into msdyn_project via the
Dataverse Web API.

Why not the Excel importer: the importer resolves lookups by the related record's
NAME, but Account names are not unique (9 projects belong to customers that
share a name with another customer), so name matching would mislink. Instead this script:
  1. signs in interactively (no app registration),
  2. reads the Accounts already loaded and maps legacy CustomerID
     (msdyn_externalaccountid) -> Account GUID,
  3. creates each project, binding Customer by that exact GUID.

It is idempotent: projects whose name already exists are skipped.
It writes project_id_map.json (ProjectID -> project GUID) for the later task load.

Requires:  python -m pip install msal requests
Set DATAVERSE_URL to your environment, e.g. https://yourorg.crm.dynamics.com
Sign in as a user with System Administrator in that environment.
"""

import csv
import json
import os
import sys

try:
    import msal
    import requests
except ImportError:
    sys.exit("Missing deps. Run:  python -m pip install msal requests")

ORG = os.environ.get("DATAVERSE_URL", "").rstrip("/")
if not ORG:
    sys.exit("Set DATAVERSE_URL first, e.g. https://yourorg.crm.dynamics.com")
API = f"{ORG}/api/data/v9.2"
CLIENT_ID = "51f81489-12ee-4a9e-aaae-a2591f45987d"   # MS public client, pre-consented for Dataverse
AUTHORITY = "https://login.microsoftonline.com/organizations"
SCOPES = [f"{ORG}/.default"]

HERE = os.path.dirname(os.path.abspath(__file__))
CLEAN = os.path.join(HERE, "clean_output")


def get_token():
    app = msal.PublicClientApplication(CLIENT_ID, authority=AUTHORITY)
    flow = app.initiate_device_flow(scopes=SCOPES)
    if "user_code" not in flow:
        sys.exit(f"Failed to start device flow: {flow.get('error_description', flow)}")
    print("\n" + "=" * 60, flush=True)
    print(flow["message"], flush=True)   # -> go to microsoft.com/devicelogin and enter the code
    print("=" * 60 + "\n", flush=True)
    result = app.acquire_token_by_device_flow(flow)  # blocks until you finish sign-in
    if "access_token" not in result:
        sys.exit(f"Auth failed: {result.get('error_description', result)}")
    return result["access_token"]


def headers(token):
    return {
        "Authorization": f"Bearer {token}",
        "OData-MaxVersion": "4.0",
        "OData-Version": "4.0",
        "Accept": "application/json",
        "Content-Type": "application/json; charset=utf-8",
    }


def get_account_map(sess):
    """CustomerID (msdyn_externalaccountid) -> account GUID."""
    m = {}
    url = f"{API}/accounts?$select=accountid,msdyn_externalaccountid&$filter=msdyn_externalaccountid ne null"
    while url:
        r = sess.get(url)
        r.raise_for_status()
        data = r.json()
        for a in data["value"]:
            m[a["msdyn_externalaccountid"]] = a["accountid"]
        url = data.get("@odata.nextLink")
    return m


def get_existing_project_subjects(sess):
    subjects = set()
    url = f"{API}/msdyn_projects?$select=msdyn_subject"
    while url:
        r = sess.get(url)
        r.raise_for_status()
        data = r.json()
        for p in data["value"]:
            if p.get("msdyn_subject"):
                subjects.add(p["msdyn_subject"])
        url = data.get("@odata.nextLink")
    return subjects


def main():
    token = get_token()
    sess = requests.Session()
    sess.headers.update(headers(token))

    acct = get_account_map(sess)
    print(f"Mapped {len(acct)} accounts by legacy CustomerID.")

    existing = get_existing_project_subjects(sess)
    map_path = os.path.join(HERE, "project_id_map.json")
    proj_map = json.load(open(map_path)) if os.path.exists(map_path) else {}   # keep earlier runs
    rows = list(csv.DictReader(open(os.path.join(CLEAN, "clean_projects.csv"), encoding="utf-8")))

    created = skipped = failed = 0
    for p in rows:
        subject = p["ProjectName"].strip()
        cid = p["CustomerID"]
        if subject in existing:
            skipped += 1
            continue
        acct_id = acct.get(cid)
        if not acct_id:
            print(f"  ! no account for CustomerID {cid} (project {p['ProjectID']}) - skipped")
            failed += 1
            continue
        body = {
            "msdyn_subject": subject,
            "msdyn_customer@odata.bind": f"/accounts({acct_id})",
        }
        r = sess.post(f"{API}/msdyn_projects", data=json.dumps(body))
        if r.status_code in (200, 201, 204):
            entity_url = r.headers.get("OData-EntityId", "")
            guid = entity_url.split("(")[-1].rstrip(")") if "(" in entity_url else None
            proj_map[p["ProjectID"]] = guid
            created += 1
        else:
            failed += 1
            if failed <= 3:
                print(f"  FAIL project {p['ProjectID']} ({subject}): {r.status_code} {r.text[:400]}")

    with open(map_path, "w") as f:
        json.dump(proj_map, f, indent=2)

    print(f"\nProjects: created {created}, skipped(existing) {skipped}, failed {failed}")
    print(f"project_id_map.json written with {len(proj_map)} entries.")


if __name__ == "__main__":
    main()
