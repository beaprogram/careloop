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

## D-008: Row locking with a status recheck for reservations

`ReservationService` locks the requested items with `SELECT ... FOR UPDATE`, then checks the status again after the lock is granted. A second transaction waits for the lock, then reads the committed status and gets `ITEM_NOT_AVAILABLE` (HTTP 409 from the REST endpoint). The service is bulk safe: one locking query, a savepoint and two DML statements for any number of requests. Duplicate items inside one request are rejected with `DUPLICATE_IN_REQUEST`.

## D-009: Loan dates are stamped by a before trigger

`LoanTrigger` (one trigger on Loan__c) calls `LoanTriggerHandler`, which stamps Reserved On, Checked Out On, Returned On and a default due date when the status changes. Because the trigger sets these fields, staff only need edit access to the fields they really choose (due date and channel), and user mode DML still works.

## D-010: Intake logic in an autolaunched subflow

Screen flows cannot be run from Apex tests. The intake screen flow `CareLoop_Intake` only collects input, and all logic lives in the autolaunched subflow `CareLoop_Intake_Reserve`, which Apex tests run with `Flow.Interview.createInterview`. The subflow finds or creates the borrower by email, calls the reservation Apex action and sends every fault to one assignment that returns `FLOW_FAULT` and the fault message instead of failing.

## D-011: Concurrency is proven outside Apex tests

Apex tests run in one transaction and cannot send parallel requests. `scripts/concurrency/reserve-race.mjs` sends many requests for the same item at the same moment to the REST endpoint in the scratch org, checks that exactly one wins, then deletes the test loan and frees the item. It authenticates through `@salesforce/core` using the existing CLI login, and never prints or saves the access token.

## D-012: eslint 9 instead of the template's eslint 10

The Salesforce DX template lists `eslint ^10`, but `@babel/eslint-parser`, which the LWC eslint plugin needs, only supports eslint up to 9 (see RB-003). eslint is pinned to `^9.39.0` so `npm install` resolves without `--force`.

## D-013: One checkout service for both screens

`CheckoutService` holds the checkout, return and cancel rules, with row locks and status rechecks like the reservation service. The legacy Visualforce controller and the future LWC both call it, so the migration changes only the screen. A new `Checkout_Channel__c` field records which screen handed each item out, so the rollout can be watched in a report.

## D-014: Item search calls Apex imperatively, not with @wire

Availability changes every time someone reserves an item, so search results must not come from the Lightning Data Service cache. `searchItems` is not cacheable and is called imperatively after a 300 ms pause in typing. Only the category list, which rarely changes, uses `cacheable=true`.

## D-015: Keyboard and screen reader support in the item search

Rows use native `<button>` elements with an `aria-label` that names the asset tag and model, so every action works with Tab and Enter. Opening the reserve panel moves focus to its heading, Escape closes it and focus returns to the row button that opened it. Result counts, successes and errors are announced in a polite live region, and errors also use `role="alert"`. Jest runs axe-core rules with `@sa11y/jest`. jsdom has no canvas, so colour contrast is not checked in Jest.
