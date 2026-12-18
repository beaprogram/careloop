#!/usr/bin/env node
// Records the Salesforce Query Plan for the queries CareLoop cares about at volume, plus the
// round-trip time of each query (median of 5 runs, measured from this machine).
//
// Usage: node scripts/perf/query-plan.mjs --org careloop-dev --label before --out docs/results/x.json
// The access token stays in memory only.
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
const API = "v68.0";
const connection = (await Org.create({ aliasOrUsername: org })).getConnection(
  API.slice(1)
);
await connection.refreshAuth();
const { accessToken, instanceUrl } = connection;
const headers = { Authorization: `Bearer ${accessToken}` };

async function get(path) {
  const res = await fetch(`${instanceUrl}${path}`, { headers });
  if (!res.ok) {
    throw new Error(`${res.status} ${await res.text()}`);
  }
  return res.json();
}

// A real serial number from the loaded history, so the query returns one row.
const sample = (
  await get(
    `/services/data/${API}/query?q=${encodeURIComponent("SELECT Serial_Number__c FROM Equipment_Item__c WHERE Asset_Tag__c = 'HX-025000'")}`
  )
).records[0];
if (!sample) {
  throw new Error("Load the synthetic history first (docs/bulk-load.md).");
}

const QUERIES = {
  "Item by serial number (recall lookup)": `SELECT Id, Asset_Tag__c, Status__c FROM Equipment_Item__c WHERE Serial_Number__c = '${sample.Serial_Number__c}'`,
  "Item by asset tag (control: unique external ID)":
    "SELECT Id, Status__c FROM Equipment_Item__c WHERE Asset_Tag__c = 'HX-025000'",
  "Loan history of one borrower (control: lookup)":
    "SELECT Id, Name, Status__c FROM Loan__c WHERE Borrower__r.Borrower_Key__c = 'HIST-B-00042'",
  "Open loans for the reminder flow":
    "SELECT Id, Due_Date__c FROM Loan__c WHERE Status__c = 'On Loan'",
  "Staff item search (Available items, text match)":
    "SELECT Id, Asset_Tag__c FROM Equipment_Item__c WHERE Status__c = 'Available' AND (Asset_Tag__c LIKE '%CL-00%' OR Equipment_Model__r.Name LIKE '%CL-00%') ORDER BY Asset_Tag__c LIMIT 50"
};

const median = (xs) => [...xs].sort((x, y) => x - y)[Math.floor(xs.length / 2)];
const results = [];
for (const [name, soql] of Object.entries(QUERIES)) {
  // eslint-disable-next-line no-await-in-loop
  const explain = await get(
    `/services/data/${API}/query?explain=${encodeURIComponent(soql)}`
  );
  const plans = explain.plans.map((p) => ({
    leadingOperationType: p.leadingOperationType,
    relativeCost: p.relativeCost,
    cardinality: p.cardinality,
    sobjectCardinality: p.sobjectCardinality,
    fields: p.fields,
    notes: (p.notes ?? []).map((n) => n.description)
  }));
  const times = [];
  let rows = 0;
  for (let i = 0; i < 5; i++) {
    const t0 = performance.now();
    // eslint-disable-next-line no-await-in-loop
    const r = await get(
      `/services/data/${API}/query?q=${encodeURIComponent(soql)}`
    );
    times.push(Math.round(performance.now() - t0));
    rows = r.totalSize;
  }
  results.push({
    name,
    soql: soql.replace(sample.Serial_Number__c, "<serial>"),
    rows,
    medianMs: median(times),
    chosenPlan: plans[0],
    allPlans: plans
  });
}

const output = {
  label: args.label ?? "",
  org,
  date: new Date().toISOString().slice(0, 10),
  api: API,
  results
};
if (args.out) {
  writeFileSync(args.out, JSON.stringify(output, null, 2) + "\n");
}
for (const r of results) {
  const p = r.chosenPlan;
  console.log(
    `${r.name}: ${p.leadingOperationType} cost=${p.relativeCost} card=${p.cardinality}/${p.sobjectCardinality} rows=${r.rows} median=${r.medianMs}ms`
  );
}
