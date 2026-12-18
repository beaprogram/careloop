#!/usr/bin/env node
// Sends many reservation requests for the SAME item at the same moment and checks that exactly
// one wins. Apex tests run in one transaction, so they cannot prove this; this script can.
//
// Usage: node scripts/concurrency/reserve-race.mjs --org careloop-dev --rounds 10 --concurrency 25
// Needs: sf CLI logged in to the org, and the CareLoop Staff and CareLoop Admin permission sets.
// Auth comes from the existing sf CLI login through @salesforce/core. The access token stays in
// memory only. It is never printed or saved.
import { writeFileSync } from "node:fs";
import { Org } from "@salesforce/core";

const args = Object.fromEntries(
  process.argv
    .slice(2)
    .reduce(
      (pairs, value, i, all) =>
        i % 2 === 0
          ? [...pairs, [value.replace(/^--/, ""), all[i + 1]]]
          : pairs,
      []
    )
);
const org = args.org ?? "careloop-dev";
const rounds = Number(args.rounds ?? 10);
const concurrency = Number(args.concurrency ?? 25);
const out = args.out;
const API = "v68.0";

const connection = (await Org.create({ aliasOrUsername: org })).getConnection(
  API.slice(1)
);
await connection.refreshAuth();
const { accessToken, instanceUrl } = connection;
const headers = {
  Authorization: `Bearer ${accessToken}`,
  "Content-Type": "application/json"
};

async function sf(path, options = {}) {
  const res = await fetch(`${instanceUrl}${path}`, { ...options, headers });
  const text = await res.text();
  return { status: res.status, body: text ? JSON.parse(text) : null };
}
const query = async (soql) =>
  (await sf(`/services/data/${API}/query?q=${encodeURIComponent(soql)}`)).body
    .records;

const borrower = (
  await query(
    "SELECT Id FROM Contact WHERE Borrower_Key__c LIKE 'SEED-B-%' ORDER BY Borrower_Key__c LIMIT 1"
  )
)[0];
const candidates = await query(
  `SELECT Id, Asset_Tag__c FROM Equipment_Item__c WHERE Status__c = 'Available' ORDER BY Asset_Tag__c LIMIT ${rounds}`
);
if (!borrower || candidates.length < rounds) {
  throw new Error(
    `Need 1 seed borrower and ${rounds} available items. Run scripts/apex/seed.apex first.`
  );
}

const summary = {
  org: "scratch org",
  apiVersion: API,
  rounds,
  concurrencyPerRound: concurrency,
  startedAt: new Date().toISOString(),
  results: []
};
for (const item of candidates) {
  const body = JSON.stringify({ itemId: item.Id, borrowerId: borrower.Id });
  const started = Date.now();
  const responses = await Promise.all(
    Array.from({ length: concurrency }, async () => {
      const t0 = Date.now();
      const res = await fetch(
        `${instanceUrl}/services/apexrest/careloop/v1/reservations`,
        { method: "POST", headers, body }
      );
      return { status: res.status, ms: Date.now() - t0 };
    })
  );
  const counts = responses.reduce(
    (acc, r) => ({ ...acc, [r.status]: (acc[r.status] ?? 0) + 1 }),
    {}
  );
  const loans = await query(
    `SELECT Id FROM Loan__c WHERE Equipment_Item__c = '${item.Id}' AND Status__c = 'Reserved'`
  );
  const itemNow = (
    await query(
      `SELECT Status__c FROM Equipment_Item__c WHERE Id = '${item.Id}'`
    )
  )[0];
  const round = {
    assetTag: item.Asset_Tag__c,
    statusCounts: counts,
    reservedLoansForItem: loans.length,
    itemStatusAfter: itemNow.Status__c,
    wallClockMs: Date.now() - started,
    slowestRequestMs: Math.max(...responses.map((r) => r.ms)),
    pass:
      counts[201] === 1 && counts[409] === concurrency - 1 && loans.length === 1
  };
  summary.results.push(round);
  console.log(JSON.stringify(round));

  // Clean up so the demo data stays the same: delete the test loan and free the item.
  for (const loan of loans) {
    await sf(`/services/data/${API}/sobjects/Loan__c/${loan.Id}`, {
      method: "DELETE"
    });
  }
  await sf(`/services/data/${API}/sobjects/Equipment_Item__c/${item.Id}`, {
    method: "PATCH",
    body: JSON.stringify({ Status__c: "Available" })
  });
}
summary.totalRequests = rounds * concurrency;
summary.roundsPassed = summary.results.filter((r) => r.pass).length;
summary.allPassed = summary.roundsPassed === rounds;
console.log(
  `rounds=${rounds} concurrency=${concurrency} totalRequests=${summary.totalRequests} roundsPassed=${summary.roundsPassed} allPassed=${summary.allPassed}`
);
if (out) writeFileSync(out, JSON.stringify(summary, null, 2) + "\n");
process.exit(summary.allPassed ? 0 : 1);
