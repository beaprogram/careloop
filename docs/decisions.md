# Design decisions

Each decision lists what was chosen and why. Newest decisions are added at the end.

## D-001: Explicit access mode on every query and DML statement

From API version 67.0, Apex database operations run in user mode by default (see RB-002). CareLoop targets API 68.0, so every SOQL query declares `WITH USER_MODE` or `WITH SYSTEM_MODE`, and every DML statement uses `as user`, `as system` or an `AccessLevel` argument. Code that serves a person uses user mode. System mode is only used where the comment beside it explains why (for example test setup, or a service that must change records the user cannot edit directly, such as an item status).

## D-002: Equipment status is owned by Apex services

`Equipment_Item__c.Status__c` is required and tracked in field history. Staff can read it but the lifecycle changes (reserve, check out, return, hold) go through Apex services so that row locking and status rechecks always happen in one place.

## D-003: Staff can read all borrower contacts

Contacts with no Account are private to their owner. Two options were considered: put every borrower under one shared Account, or give CareLoop Staff the View All permission on Contact. One shared Account would cause account data skew once thousands of synthetic borrowers are loaded in checkpoint 10 (Salesforce warns about more than 10,000 child records on one Account). CareLoop Staff therefore has View All on Contact, while edit stays limited to records the user can already edit.

## D-004: Four permission sets

- CareLoop Staff: daily lending work.
- CareLoop Safety Reviewer: reviews recall matches and places holds. Assigned together with Staff.
- CareLoop Integration: API only, least privilege, for the external inspection tool.
- CareLoop Admin: setup and data loads only. It is generated from every custom field in the repo so that seed scripts and Bulk API loads can write fields that Staff can only read.

## D-005: Seed data in anonymous Apex, not a tree import

Loan dates must be relative to the day the seed runs, or overdue demos stop working after a few weeks. `scripts/apex/seed.apex` computes dates from today, uses fictional names, `example.com` emails and `555` phone numbers, and stops if the seed asset tags already exist.

## D-006: Some demo models use product names from public recall notices

The recall matching demo needs inventory that can plausibly match real notices. Four of the eight seed models (Medline Bariatric Rollator, Raz Shower Commode Chair, TiLite Manual Wheelchair, PCP Bathtub Transfer Bench) use product names taken from public Government of Canada recall notices. The lending program and its items are fictional. No item is ever treated as affected until a person confirms the match against the official notice.

## D-007: Loan policy values live in custom metadata

`Loan_Policy__mdt.Default` holds loan length, reminder days, the match threshold and the callout attempt limit. All values are invented demo values and the record says so. Custom metadata is deployable, testable and does not use SOQL limits when read with `getInstance`.
