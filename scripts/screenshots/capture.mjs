#!/usr/bin/env node
// Captures README screenshots from a scratch org with headless Chrome over the DevTools protocol.
// No extra packages. The session comes from the sf CLI login and stays in memory only; it is
// never printed or written to disk. Chrome's profile folder is given with --profile.
//
// Usage: node scripts/screenshots/capture.mjs --org careloop-dev --profile <dir> --out docs/screenshots
import { spawn } from "node:child_process";
import { mkdirSync, writeFileSync } from "node:fs";
import { setTimeout as sleep } from "node:timers/promises";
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
const out = args.out ?? "docs/screenshots";
const only = args.only ? args.only.split(",") : null;
if (!args.profile) {
  throw new Error("Pass --profile <dir> for Chrome's temporary profile.");
}
mkdirSync(out, { recursive: true });
const CHROME =
  args.chrome ?? "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome";
const PORT = 9333;

const connection = (await Org.create({ aliasOrUsername: org })).getConnection(
  "68.0"
);
await connection.refreshAuth();
const lightningBase = connection.instanceUrl.replace(
  ".my.salesforce.com",
  ".lightning.force.com"
);

const chrome = spawn(
  CHROME,
  [
    "--headless=new",
    `--remote-debugging-port=${PORT}`,
    `--user-data-dir=${args.profile}`,
    "--window-size=1440,900",
    "--hide-scrollbars",
    "--no-first-run",
    "--no-default-browser-check",
    "about:blank"
  ],
  { stdio: "ignore" }
);

async function target() {
  for (let i = 0; i < 50; i++) {
    try {
      // eslint-disable-next-line no-await-in-loop
      const list = await (
        await fetch(`http://127.0.0.1:${PORT}/json/list`)
      ).json();
      const page = list.find((t) => t.type === "page");
      if (page) {
        return page.webSocketDebuggerUrl;
      }
    } catch {
      // Chrome is still starting.
    }
    // eslint-disable-next-line no-await-in-loop
    await sleep(200);
  }
  throw new Error("Chrome did not start");
}

const ws = new WebSocket(await target());
await new Promise((resolve) =>
  ws.addEventListener("open", resolve, { once: true })
);
let nextId = 1;
const pending = new Map();
ws.addEventListener("message", (event) => {
  const msg = JSON.parse(event.data);
  if (msg.id && pending.has(msg.id)) {
    pending.get(msg.id)(msg);
    pending.delete(msg.id);
  }
});
const send = (method, params = {}) =>
  new Promise((resolve) => {
    const id = nextId++;
    pending.set(id, resolve);
    ws.send(JSON.stringify({ id, method, params }));
  });

// Lightning patches querySelector inside components, so look elements up with the DevTools DOM API.
async function find(selector) {
  const { result: doc } = await send("DOM.getDocument", {
    depth: -1,
    pierce: true
  });
  const res = await send("DOM.querySelectorAll", {
    nodeId: doc.root.nodeId,
    selector
  });
  return res.result?.nodeIds ?? [];
}

async function waitFor(selector, timeoutMs = 30000) {
  const start = Date.now();
  while (Date.now() - start < timeoutMs) {
    // eslint-disable-next-line no-await-in-loop
    if ((await find(selector)).length > 0) {
      return true;
    }
    // eslint-disable-next-line no-await-in-loop
    await sleep(500);
  }
  return false;
}

async function click(selector, index = 0) {
  const ids = await find(selector);
  if (!ids[index]) {
    return false;
  }
  const { result } = await send("DOM.getBoxModel", { nodeId: ids[index] });
  const q = result.model.content;
  const x = (q[0] + q[4]) / 2;
  const y = (q[1] + q[5]) / 2;
  for (const type of ["mousePressed", "mouseReleased"]) {
    // eslint-disable-next-line no-await-in-loop
    await send("Input.dispatchMouseEvent", {
      type,
      x,
      y,
      button: "left",
      clickCount: 1
    });
  }
  return true;
}

async function shot(name) {
  const { result } = await send("Page.captureScreenshot", { format: "png" });
  writeFileSync(`${out}/${name}.png`, Buffer.from(result.data, "base64"));
  console.log(`saved ${out}/${name}.png`);
}

await send("Page.enable");
await send("DOM.enable");
await send("Runtime.enable");
await send("Emulation.setDeviceMetricsOverride", {
  width: 1440,
  height: 900,
  deviceScaleFactor: 1,
  mobile: false
});
// Log in through frontdoor with the CLI session. The URL is never printed.
await send("Page.navigate", {
  url: `${connection.instanceUrl}/secur/frontdoor.jsp?sid=${encodeURIComponent(connection.accessToken)}&retURL=${encodeURIComponent("/lightning/n/Recall_Review")}`
});
await sleep(8000);
// Open the CareLoop app so its navigation bar shows in every screenshot.
await send("Page.navigate", {
  url: `${lightningBase}/lightning/app/c__CareLoop`
});
await sleep(8000);

const SHOTS = [
  {
    name: "01-recall-review",
    path: "/lightning/n/Recall_Review",
    ready: "button[data-match-id]"
  },
  {
    name: "02-recall-review-panel",
    path: "/lightning/n/Recall_Review",
    ready: "button[data-match-id]",
    act: ["button[data-match-id]", 3],
    after: "[data-id='panel-heading']",
    height: 1330
  },
  {
    name: "03-item-search",
    path: "/lightning/n/Item_Search",
    ready: "button[data-item-id]"
  },
  {
    name: "04-checkout",
    path: "/lightning/n/Loan_Checkout",
    ready: "c-loan-checkout table, c-checkout-router iframe",
    height: 1000
  },
  {
    name: "05-integration-logs",
    path: "/lightning/o/Integration_Log__c/list?filterName=Needs_Attention",
    ready: "table tbody tr"
  }
];

for (const s of SHOTS.filter((x) => !only || only.includes(x.name))) {
  // eslint-disable-next-line no-await-in-loop
  await send("Emulation.setDeviceMetricsOverride", {
    width: 1440,
    height: s.height ?? 900,
    deviceScaleFactor: 1,
    mobile: false
  });
  // eslint-disable-next-line no-await-in-loop
  await send("Page.navigate", { url: `${lightningBase}${s.path}` });
  // eslint-disable-next-line no-await-in-loop
  const ok = await waitFor(s.ready, 45000);
  if (!ok) {
    console.log(`not ready: ${s.name}`);
  }
  if (s.act) {
    // eslint-disable-next-line no-await-in-loop
    await sleep(1500);
    // eslint-disable-next-line no-await-in-loop
    await click(s.act[0], s.act[1]);
    // eslint-disable-next-line no-await-in-loop
    await waitFor(s.after, 15000);
  }
  // eslint-disable-next-line no-await-in-loop
  await sleep(2500);
  // eslint-disable-next-line no-await-in-loop
  await shot(args.suffix ? `${s.name}-${args.suffix}` : s.name);
}

ws.close();
chrome.kill();
