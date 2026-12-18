#!/usr/bin/env python3
"""Generates synthetic loan history as CSV files for the Bulk API 2.0.

All people and items are invented. Output (in --out):
  contacts.csv  borrowers, upsert on Borrower_Key__c
  items.csv     retired items with serial numbers, upsert on Asset_Tag__c
  loans.csv     returned loans, upsert on Source_Id__c, linked by external IDs

Usage:
  python3 scripts/bulk/generate_history.py --out <dir> --models <id,id,...> \
      --borrowers 20000 --items 50000 --loans 100000
The same arguments always produce the same files (fixed random seed).
"""
import argparse
import csv
import datetime as dt
import os
import random

p = argparse.ArgumentParser()
p.add_argument("--out", required=True)
p.add_argument("--models", required=True, help="comma-separated Equipment_Model__c Ids")
p.add_argument("--borrowers", type=int, default=20000)
p.add_argument("--items", type=int, default=50000)
p.add_argument("--loans", type=int, default=100000)
p.add_argument("--seed", type=int, default=42)
a = p.parse_args()

rng = random.Random(a.seed)
models = [m.strip() for m in a.models.split(",") if m.strip()]
os.makedirs(a.out, exist_ok=True)

FIRST = ["Alex", "Sam", "Jordan", "Taylor", "Casey", "Riley", "Morgan", "Jamie", "Avery", "Quinn"]


def serial(i):
    # Invented format: SYN-<5 letters/digits>-<6 digits>. Unique per item.
    letters = "".join(rng.choice("ABCDEFGHJKLMNPQRSTUVWXYZ23456789") for _ in range(5))
    return f"SYN-{letters}-{i:06d}"


with open(os.path.join(a.out, "contacts.csv"), "w", newline="") as fh:
    w = csv.writer(fh, lineterminator="\n")
    w.writerow(["FirstName", "LastName", "Email", "Borrower_Key__c"])
    for i in range(1, a.borrowers + 1):
        w.writerow([rng.choice(FIRST), f"History {i:05d}", f"history{i:05d}@example.com", f"HIST-B-{i:05d}"])

with open(os.path.join(a.out, "items.csv"), "w", newline="") as fh:
    w = csv.writer(fh, lineterminator="\n")
    w.writerow(["Asset_Tag__c", "Serial_Number__c", "Equipment_Model__c", "Status__c"])
    for i in range(1, a.items + 1):
        w.writerow([f"HX-{i:06d}", serial(i), rng.choice(models), "Retired"])

start = dt.date(2021, 1, 1)
with open(os.path.join(a.out, "loans.csv"), "w", newline="") as fh:
    w = csv.writer(fh, lineterminator="\n")
    w.writerow([
        "Source_Id__c", "Equipment_Item__r.Asset_Tag__c", "Borrower__r.Borrower_Key__c", "Status__c",
        "Channel__c", "Reserved_On__c", "Checked_Out_On__c", "Due_Date__c", "Returned_On__c",
    ])
    for i in range(1, a.loans + 1):
        reserved = start + dt.timedelta(days=rng.randrange(0, 1400))
        out = reserved + dt.timedelta(days=rng.randrange(0, 4))
        due = out + dt.timedelta(days=28)
        back = out + dt.timedelta(days=rng.randrange(5, 45))
        w.writerow([
            f"HIST-L-{i:06d}", f"HX-{rng.randrange(1, a.items + 1):06d}", f"HIST-B-{rng.randrange(1, a.borrowers + 1):05d}",
            "Returned", "Data Load", f"{reserved}T15:00:00Z", f"{out}T16:00:00Z", f"{due}", f"{back}T17:00:00Z",
        ])
print(f"wrote {a.borrowers} contacts, {a.items} items, {a.loans} loans to {a.out}")
