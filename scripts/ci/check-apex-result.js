#!/usr/bin/env node
/*
 * Checks a finished Apex test result against the test methods in the deployed source.
 * The step passes only when every expected test method and test setup method ran,
 * every test method passed, nothing else ran and org-wide coverage is at least 75%
 * (docs/runbook.md RB-015).
 *
 * Usage: node scripts/ci/check-apex-result.js <classes dir> <test-result-707....json>
 * Exit codes: 0 all expected tests ran and passed, 1 anything else.
 */
"use strict";

const fs = require("fs");
const path = require("path");

// Salesforce needs 75% org-wide coverage to deploy to production. A lower number here, or
// none, means coverage was not measured or has dropped.
const MIN_COVERAGE = 75;

// Remove comments and string literals so annotations inside them are not counted.
// One pass, left to right, so "//" inside a string such as a URL is not a comment.
function stripApex(source) {
  return source.replace(
    /\/\*[\s\S]*?\*\/|\/\/[^\n]*|'(?:\\.|[^'\\\n])*'/g,
    (token) => (token.startsWith("'") ? "''" : " ")
  );
}

// Returns { tests: ["Class.method"], setups: ["Class.method"] } for one class file.
function expectedFromClass(className, source) {
  const code = stripApex(source);
  const tests = [];
  const setups = [];
  const annotation = /@(IsTest|TestSetup)\b(\s*\([^)]*\))?/gi;
  let match;
  while ((match = annotation.exec(code)) !== null) {
    // The declaration that follows ends at the first "(" (method) or "{" (class).
    const rest = code.slice(annotation.lastIndex);
    const end = rest.search(/[({]/);
    if (end < 0) continue;
    const declaration = rest.slice(0, end);
    if (/\bclass\b/i.test(declaration)) continue;
    const name = declaration.trim().split(/\s+/).pop();
    const fullName = `${className}.${name}`;
    if (match[1].toLowerCase() === "testsetup") setups.push(fullName);
    else tests.push(fullName);
  }
  // Old style: "static testMethod void name()" without an annotation.
  const legacy = /\btestMethod\s+\w+\s+(\w+)\s*\(/gi;
  while ((match = legacy.exec(code)) !== null) {
    tests.push(`${className}.${match[1]}`);
  }
  return { tests, setups };
}

function expectedFromDir(dir) {
  const tests = [];
  const setups = [];
  for (const file of fs.readdirSync(dir).sort()) {
    if (!file.endsWith(".cls")) continue;
    const className = path.basename(file, ".cls");
    const found = expectedFromClass(
      className,
      fs.readFileSync(path.join(dir, file), "utf8")
    );
    tests.push(...found.tests);
    setups.push(...found.setups);
  }
  return { tests, setups };
}

function difference(a, b) {
  const other = new Set(b);
  return [...new Set(a)].filter((x) => !other.has(x)).sort();
}

function check(expected, result) {
  const problems = [];
  const summary = result.summary || {};
  const tests = result.tests || [];
  const setups = result.setup || [];
  const ranTests = tests.map((t) => t.FullName);
  const ranSetups = setups.map((t) => t.FullName);

  if (summary.outcome !== "Passed") {
    problems.push(`Run outcome is ${summary.outcome}, not Passed.`);
  }
  if (summary.failing !== 0) {
    problems.push(`${summary.failing} test(s) failed.`);
  }
  if (summary.skipped !== 0) {
    problems.push(`${summary.skipped} test(s) were skipped.`);
  }
  for (const t of tests.filter((x) => x.Outcome !== "Pass")) {
    problems.push(`${t.FullName}: ${t.Outcome}. ${t.Message || ""}`.trim());
  }
  for (const name of difference(expected.tests, ranTests)) {
    problems.push(`Expected test did not run: ${name}`);
  }
  for (const name of difference(ranTests, expected.tests)) {
    problems.push(`Unexpected test ran (not in the source): ${name}`);
  }
  for (const name of difference(expected.setups, ranSetups)) {
    problems.push(`Expected test setup did not run: ${name}`);
  }
  if (new Set(ranTests).size !== ranTests.length) {
    problems.push("The result lists a test method more than once.");
  }
  const coverage = parseInt(summary.orgWideCoverage, 10);
  if (Number.isNaN(coverage)) {
    problems.push("The result has no org-wide code coverage.");
  } else if (coverage < MIN_COVERAGE) {
    problems.push(
      `Org-wide code coverage is ${coverage}%, below ${MIN_COVERAGE}%.`
    );
  }
  if (summary.testsRan !== tests.length + setups.length) {
    problems.push(
      `Summary says ${summary.testsRan} ran, the result lists ${tests.length + setups.length}.`
    );
  }
  return problems;
}

function main(argv) {
  if (argv.length !== 2) {
    console.error(
      "Usage: check-apex-result.js <classes dir> <test-result json>"
    );
    return 1;
  }
  const expected = expectedFromDir(argv[0]);
  const result = JSON.parse(fs.readFileSync(argv[1], "utf8"));
  const problems = check(expected, result);
  const passed = (result.tests || []).filter((t) => t.Outcome === "Pass");
  console.log(
    `Expected from source: ${expected.tests.length} test methods, ${expected.setups.length} test setup methods.`
  );
  console.log(
    `Ran: ${(result.tests || []).length} test methods (${passed.length} passed), ${(result.setup || []).length} test setup methods.`
  );
  console.log(
    `Org-wide coverage: ${(result.summary || {}).orgWideCoverage || "not measured"}.`
  );
  if (problems.length > 0) {
    for (const p of problems) console.log(`::error::${p}`);
    return 1;
  }
  console.log("Every expected Apex test ran and passed.");
  return 0;
}

if (require.main === module) {
  process.exit(main(process.argv.slice(2)));
}

module.exports = { expectedFromClass, check };
