# CareLoop

A Salesforce equipment-lending app that turns live Canadian recall data into reviewed, trackable safety actions.

> **Demo project.** CareLoop is a personal learning and portfolio project. It runs a fictional community lending program and uses synthetic data only. It is not a source of safety advice. For any product recall, always read the official notice from the Government of Canada.
>
> CareLoop is not affiliated with, endorsed by or sponsored by Salesforce, the Canadian Red Cross or any government.

## What it will do

CareLoop will help staff of a fictional program lend home-recovery equipment such as wheelchairs, walkers and bath seats. Staff will reserve items, hand them out, take them back, inspect them and follow up on overdue loans.

Its main feature will be a safety loop:

1. Read public Government of Canada recall data for medical devices.
2. Find loaned equipment that might be affected and show why it might match.
3. Ask a staff member to review each possible match against the official notice.
4. Only after a person confirms, place the item on safety hold and create a follow-up task for each borrower.

By design, CareLoop will never place a hold automatically from a text match.

## Project status

Only finished work is marked Done. Everything else is planned and may change.

| Step | Work | Status |
|---|---|---|
| 0a | Salesforce DX project and Git repository | Done |
| 0b | First scratch org | Planned |
| 1 | Data model, permission sets, synthetic seed data | Planned |
| 2 | Intake screen flow and reservation service with row locking | Planned |
| 3 | Visualforce checkout page | Planned |
| 4 | Lightning Web Component item search and reserve | Planned |
| 5 | Recall callout through the relay contract | Planned |
| 6 | GitHub Actions pipeline with scratch org tests | Planned |
| 7 | Recall matching, human review, safety hold, borrower tasks | Planned |
| 8 | Relay failure handling, retries, inbound inspection API | Planned |
| 9 | Overdue and inspection flows, Visualforce to LWC migration | Planned |
| 10 | Bulk API 2.0 load and query tuning | Planned |
| 11 | Support drills and runbook | Planned |
| 12 | Architecture diagram, screenshots, measured results, demo script | Planned |

## Planned architecture

- **Salesforce:** custom objects, Apex services and selectors, Flow, Lightning Web Components, a Visualforce page and a printable PDF.
- **recall-relay:** a small Spring Boot service that downloads the recall feed, keeps medical device notices and returns small pages of changes to Salesforce.
- **CI:** GitHub Actions with Salesforce DX scratch orgs, static analysis, Jest and Apex tests.

## Data source

Recall data will come from the Government of Canada Recalls and Safety Alerts open dataset:
https://open.canada.ca/data/en/dataset/d38de914-c94c-429b-8ab1-8776c31643e3

The licence and required attribution will be added here after the licence on the dataset page has been checked. Tests will use a small saved sample, so they will not depend on the live feed.

## Privacy

All people in this project will be synthetic. CareLoop will store no diagnosis, health card number or other health information.

## Results

No results are published yet. Every number added to this section will come from a command that was run, and the command will be listed beside it.
