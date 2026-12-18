#!/usr/bin/env node
// Exercises the inbound inspections API over real HTTP against a scratch org:
//   1. a new inspection (expect 201 applied)
//   2. the same message again (expect 200 duplicate)
//   3. an older inspection arriving late (expect 201 stored_not_applied)
//   4. N parallel copies of one new message (expect exactly one 201, the rest 200 duplicate)
// Then it deletes the inspections it created and restores the item's last-inspection fields.
//
// Usage: node scripts/inspection/send-inspections.mjs --org careloop-dev --copies 20
// Runs as the sf CLI user (an admin). A dedicated integration user with only the CareLoop
// Integration permission set is the intended sender; see docs/blocked.md. Apex tests cover the
// permission set itself. The access token stays in memory only.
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
const copies = Number(args.copies ?? 20);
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
const send = (message) =>
  sf("/services/apexrest/careloop/v1/inspections", {
    method: "POST",
    body: JSON.stringify(message)
  });

const [item] = await query(
  "SELECT Id, Asset_Tag__c, Last_Inspection_At__c, Last_Inspected_On__c, Last_Inspection_Result__c FROM Equipment_Item__c WHERE Asset_Tag__c LIKE 'CL-%' ORDER BY Asset_Tag__c LIMIT 1"
);
if (!item) {
  throw new Error("No seed items. Run scripts/apex/seed.apex first.");
}
const run = Date.now().toString(36);
const hoursAgo = (h) => new Date(Date.now() - h * 3600 * 1000).toISOString();
const msg = (id, at, result) => ({
  messageId: `demo-${run}-${id}`,
  assetTag: item.Asset_Tag__c,
  inspectedAt: at,
  result,
  notes: "Synthetic inspection from the API check script.",
  inspectorRef: "INSP-DEMO"
});

const results = [];
const check = (name, got, expected) => {
  const ok =
    got.status === expected.status && got.body?.status === expected.kind;
  results.push({ name, http: got.status, status: got.body?.status, ok });
};

try {
  const first = msg("a", hoursAgo(2), "Pass");
  check("new inspection", await send(first), { status: 201, kind: "applied" });
  check("same message again", await send(first), {
    status: 200,
    kind: "duplicate"
  });
  check(
    "older message arrives late",
    await send(msg("b", hoursAgo(30), "Fail")),
    {
      status: 201,
      kind: "stored_not_applied"
    }
  );

  const racing = msg("c", hoursAgo(1), "Needs Repair");
  const parallel = await Promise.all(
    Array.from({ length: copies }, () => send(racing))
  );
  const created = parallel.filter((r) => r.status === 201).length;
  const duplicates = parallel.filter(
    (r) => r.status === 200 && r.body?.status === "duplicate"
  ).length;
  const other = parallel.length - created - duplicates;
  results.push({
    name: `${copies} parallel copies of one message`,
    created,
    duplicates,
    other,
    ok: created === 1 && duplicates === copies - 1
  });

  const stored = await query(
    `SELECT Message_Id__c, Applied__c FROM Inspection__c WHERE Message_Id__c LIKE 'demo-${run}-%' ORDER BY Message_Id__c`
  );
  const [after] = await query(
    `SELECT Last_Inspection_Result__c FROM Equipment_Item__c WHERE Id = '${item.Id}'`
  );
  results.push({
    name: "records stored",
    inspections: stored.length,
    applied: stored
      .filter((s) => s.Applied__c)
      .map((s) => s.Message_Id__c.slice(-1)),
    itemResult: after.Last_Inspection_Result__c,
    ok:
      stored.length === 3 && after.Last_Inspection_Result__c === "Needs Repair"
  });
} finally {
  const created = await query(
    `SELECT Id FROM Inspection__c WHERE Message_Id__c LIKE 'demo-${run}-%'`
  );
  for (const rec of created) {
    // eslint-disable-next-line no-await-in-loop
    await sf(`/services/data/${API}/sobjects/Inspection__c/${rec.Id}`, {
      method: "DELETE"
    });
  }
  await sf(`/services/data/${API}/sobjects/Equipment_Item__c/${item.Id}`, {
    method: "PATCH",
    body: JSON.stringify({
      Last_Inspection_At__c: item.Last_Inspection_At__c,
      Last_Inspected_On__c: item.Last_Inspected_On__c,
      Last_Inspection_Result__c: item.Last_Inspection_Result__c
    })
  });
  results.push({ name: "cleanup", deleted: created.length, ok: true });
}

console.log(JSON.stringify({ org, run, results }, null, 2));
process.exitCode = results.every((r) => r.ok) ? 0 : 1;
