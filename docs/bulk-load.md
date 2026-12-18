# Synthetic history load (Bulk API 2.0)

CareLoop loads invented loan history so query performance can be measured at a realistic volume. Every person, item and serial number is synthetic.

## What gets loaded

| File           | Object              | Rows    | Upsert key        | Notes                                                      |
| -------------- | ------------------- | ------- | ----------------- | ---------------------------------------------------------- |
| `contacts.csv` | Contact (borrowers) | 20,000  | `Borrower_Key__c` | `HIST-B-00001`...; emails at example.com                   |
| `items.csv`    | Equipment_Item__c   | 50,000  | `Asset_Tag__c`    | Status Retired, so the staff screens are unchanged         |
| `loans.csv`    | Loan__c             | 100,000 | `Source_Id__c`    | Status Returned, 2021 to 2024, linked through external IDs |

Every load is an upsert on an external ID, so running it again updates the same records instead of creating duplicates.

## Size check first

Scratch orgs have 500 MB of data storage and most records count as 2 KB. 170,000 records is about 340 MB, which leaves room for the rest of the demo. Check before loading:

```sh
sf limits api display --target-org careloop-dev --json | jq '.result[] | select(.name=="DataStorageMB")'
```

## Steps

```sh
source /Volumes/PortableSSD/DevTools/careloop-env.sh
OUT=<a folder outside the repo>
MODELS=$(sf data query --target-org careloop-dev --query "SELECT Id FROM Equipment_Model__c ORDER BY Name" --json | jq -r '[.result.records[].Id] | join(",")')
python3 scripts/bulk/generate_history.py --out "$OUT" --models "$MODELS"
sf data upsert bulk --sobject Contact --file "$OUT/contacts.csv" --external-id Borrower_Key__c --line-ending LF --wait 60 --target-org careloop-dev
sf data upsert bulk --sobject Equipment_Item__c --file "$OUT/items.csv" --external-id Asset_Tag__c --line-ending LF --wait 60 --target-org careloop-dev
sf data upsert bulk --sobject Loan__c --file "$OUT/loans.csv" --external-id Source_Id__c --line-ending LF --wait 60 --target-org careloop-dev
```

Load in this order: loans refer to borrowers and items through their external IDs (`Borrower__r.Borrower_Key__c`, `Equipment_Item__r.Asset_Tag__c`).

The running user needs the CareLoop Admin permission set: the Bulk API respects field-level security.

## Query plans

```sh
node scripts/perf/query-plan.mjs --org careloop-dev --label "<label>" --out docs/results/<file>.json
```

The script records the Query Plan (leading operation, relative cost, estimated rows) and the median round-trip time of 5 runs for each query. Results before and after indexing `Serial_Number__c` are in `docs/results/query-plan-before-2026-12-17.json` and `docs/results/query-plan-after-2026-12-17.json`.
