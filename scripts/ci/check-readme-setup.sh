#!/usr/bin/env bash
# Runs the org setup commands from the README "Run it yourself" section in a new scratch org
# (after force-app is deployed) and checks the result. Each script runs twice to show it is
# safe to run again. Prints counts only: no org URLs, usernames or session links.
#
# Usage: scripts/ci/check-readme-setup.sh <target org alias>
set -uo pipefail

ORG="${1:?target org alias required}"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
problems=0

fail() {
  echo "::error::$*"
  problems=$((problems + 1))
}

echo "== sf org assign permset --name CareLoop_Admin --name CareLoop_Staff --name CareLoop_Safety_Reviewer"
if sf org assign permset --target-org "$ORG" --name CareLoop_Admin --name CareLoop_Staff \
  --name CareLoop_Safety_Reviewer --json > "$WORK/permset.json" 2>&1; then
  jq -r '"Assigned: \([.result.successes[]?.value] | join(", "))"' "$WORK/permset.json"
else
  fail "Assigning the permission sets failed: $(jq -r '[.result.failures[]?.message] + [.message // empty] | unique | join("; ")' "$WORK/permset.json" 2> /dev/null | sed -E 's/(^|[^0-9A-Za-z])0[0-9A-Za-z]{14}([0-9A-Za-z]{3})?([^0-9A-Za-z]|$)/\1<id>\3/g')"
fi

run_apex() {
  local file="$1" label="$2" out
  out="$WORK/${label//[^a-z]/-}.json"
  echo "== sf apex run --file $file ($label)"
  if ! sf apex run --target-org "$ORG" --file "$file" --json > "$out" 2>&1; then
    fail "$file failed ($label): $(jq -r '.result.exceptionMessage // .result.compileProblem // .message // "see the CLI output"' "$out" 2> /dev/null)"
    return
  fi
  # Only the scripts' own summary lines, not the whole debug log.
  jq -r '.result.logs // ""' "$out" | grep -E 'USER_DEBUG.*(CARELOOP|Seed|seed)' | sed -E 's/.*\|USER_DEBUG\|\[[0-9]+\]\|[A-Z]+\|//' || true
}

count() {
  sf data query --target-org "$ORG" --query "$1" --json 2> /dev/null | jq -r '.result.totalSize // "query failed"'
}

check_counts() {
  local when="$1" name query expected actual
  while IFS='|' read -r name query expected; do
    actual=$(count "$query")
    if [ "$actual" = "$expected" ]; then
      echo "$when: $name = $actual"
    else
      fail "$when: $name = $actual, expected $expected"
    fi
  done << 'EOF'
Equipment models|SELECT COUNT() FROM Equipment_Model__c|8
Borrowers (contacts)|SELECT COUNT() FROM Contact|12
Equipment items|SELECT COUNT() FROM Equipment_Item__c|32
Loans|SELECT COUNT() FROM Loan__c|15
Recall notices|SELECT COUNT() FROM Recall_Notice__c|15
Recall matches|SELECT COUNT() FROM Recall_Match__c|8
EOF
}

run_apex scripts/apex/seed.apex "seed, first run"
run_apex scripts/apex/load-demo-notices.apex "demo notices, first run"
check_counts "After the first run"
run_apex scripts/apex/seed.apex "seed, second run"
run_apex scripts/apex/load-demo-notices.apex "demo notices, second run"
check_counts "After the second run"

echo "== App for: sf org open --path lightning/app/c__CareLoop"
app=$(sf data query --target-org "$ORG" --use-tooling-api --json \
  --query "SELECT DeveloperName FROM CustomApplication WHERE DeveloperName = 'CareLoop' AND NamespacePrefix = null" \
  2> /dev/null | jq -r '.result.totalSize // 0')
if [ "$app" = "1" ]; then echo "Lightning app c__CareLoop exists."; else fail "Lightning app c__CareLoop not found."; fi

if [ "$problems" -gt 0 ]; then
  echo "::error::$problems problem(s) with the README setup steps."
  exit 1
fi
echo "The README setup steps worked in this org."
