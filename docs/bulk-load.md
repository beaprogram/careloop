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

Most records count as 2 KB of data storage, so 170,000 records is about 340 MB. Do not assume the limit: older Salesforce DX documentation lists 200 MB of data storage for scratch orgs, which this load would exceed. On 2026-12-17 and again on 2026-12-18, `careloop-dev` (Developer edition scratch org) reported a maximum of 500 MB. Check your own org before loading:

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

## Verification (2026-12-18)

Checked again before publishing, in `careloop-dev`. The 170,000 figure counts distinct records created by the load. It does not count the second loan load (updates only) or deleted records.

| Bulk API 2.0 job (upsert) | External ID       | State       | Processed | Failed |
| ------------------------- | ----------------- | ----------- | --------- | ------ |
| Contact                   | `Borrower_Key__c` | JobComplete | 20,000    | 0      |
| Equipment_Item__c         | `Asset_Tag__c`    | JobComplete | 50,000    | 0      |
| Loan__c (first load)      | `Source_Id__c`    | JobComplete | 100,000   | 0      |
| Loan__c (second load)     | `Source_Id__c`    | JobComplete | 100,000   | 0      |

The second loan job processed 100,000 rows but created none: the loan count stayed at 100,015, and 100,000 loans have a `Source_Id__c`.

| Object             | Records now | Of which from the bulk load   |
| ------------------ | ----------- | ----------------------------- |
| Contact            | 20,012      | 20,000                        |
| Equipment_Item__c  | 50,032      | 50,000 (Retired)              |
| Loan__c            | 100,015     | 100,000 (with `Source_Id__c`) |
| Equipment_Model__c | 8           | 0                             |
| Recall_Notice__c   | 15          | 0                             |
| Recall_Match__c    | 8           | 0                             |
| Integration_Log__c | 7           | 0                             |

In total, 170,097 live records in these objects, 170,000 of them from the bulk load. The recycle bin holds 10 deleted loans and 12 deleted inspections from earlier test scripts, none of them from the bulk load. Data storage: 332 of 500 MB used (168 MB remaining).

Commands:

```sh
sf api request rest "/services/data/v68.0/jobs/ingest" --target-org careloop-dev
sf api request rest "/services/data/v68.0/jobs/ingest/<job id>" --target-org careloop-dev
sf data query --query "SELECT COUNT() FROM Loan__c" --target-org careloop-dev
sf data query --all-rows --query "SELECT COUNT() FROM Loan__c WHERE IsDeleted = true" --target-org careloop-dev
sf limits api display --target-org careloop-dev --json
```
