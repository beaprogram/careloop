#!/usr/bin/env bash
# Runs all local Apex tests in a scratch org and passes only when a finished result shows
# that every expected test ran and passed (docs/runbook.md RB-015).
#
# - Waits by polling the test queue instead of relying on "sf apex run test --wait".
# - A stall is a run whose queue has not finished after APEX_STALL_MINUTES.
#   On a stall the script writes a stall report (queue status, waiting classes, elapsed
#   time), aborts the queued classes and starts the whole run once more.
# - A failed test is never retried. A second stall fails the step.
#
# Usage: scripts/ci/run-apex-tests.sh <target org alias>
# Output: apex-results/attempt-<n>/ (results, stall report)
set -uo pipefail

ORG="${1:?target org alias required}"
STALL_MINUTES="${APEX_STALL_MINUTES:-15}"
POLL_SECONDS="${APEX_POLL_SECONDS:-20}"
CLASSES_DIR="${APEX_CLASSES_DIR:-force-app/main/default/classes}"
OUT="${APEX_OUTPUT_DIR:-apex-results}"
HERE="$(cd "$(dirname "$0")" && pwd)"
MAX_ATTEMPTS=2

mkdir -p "$OUT"

summary() {
  if [ -n "${GITHUB_STEP_SUMMARY:-}" ]; then echo "$*" >> "$GITHUB_STEP_SUMMARY"; fi
}

mmss() { printf '%dm%02ds' $(($1 / 60)) $(($1 % 60)); }

# Prints "Status=count ..." for the run's queue items, or nothing if the query fails.
queue_counts() {
  sf data query --target-org "$ORG" --json \
    --query "SELECT Status, COUNT(Id) n FROM ApexTestQueueItem WHERE ParentJobId = '$1' GROUP BY Status" \
    2> /dev/null | jq -r 'select(.status == 0) | [.result.records[] | "\(.Status)=\(.n)"] | join(" ")'
}

# True when the run has queue items and all of them are in a final state.
queue_finished() {
  local counts="$1"
  [ -n "$counts" ] || return 1
  ! grep -qvE '^(Completed|Failed|Aborted)=' <<< "$(tr ' ' '\n' <<< "$counts")"
}

write_stall_report() {
  local run_id="$1" elapsed="$2" report="$3"
  {
    echo "Apex test run $run_id stalled."
    echo "Elapsed: $(mmss "$elapsed") (stall limit ${STALL_MINUTES}m)"
    echo "Recorded at: $(date -u +%Y-%m-%dT%H:%M:%SZ)"
    echo
    echo "Queue status:"
    echo "  $(queue_counts "$run_id")"
    echo
    echo "Run progress (ApexTestRunResult):"
    sf data query --target-org "$ORG" --json \
      --query "SELECT Status, ClassesEnqueued, ClassesCompleted, MethodsEnqueued, MethodsCompleted, MethodsFailed, StartTime FROM ApexTestRunResult WHERE AsyncApexJobId = '$run_id'" \
      2> /dev/null | jq -r '.result.records[]? | "  \(.Status): classes \(.ClassesCompleted)/\(.ClassesEnqueued), methods \(.MethodsCompleted)/\(.MethodsEnqueued), failed \(.MethodsFailed), started \(.StartTime)"'
    echo
    echo "Classes not completed (class, status, progress):"
    sf data query --target-org "$ORG" --json \
      --query "SELECT ApexClass.Name, Status, ExtendedStatus, CreatedDate FROM ApexTestQueueItem WHERE ParentJobId = '$run_id' AND Status != 'Completed' ORDER BY ApexClass.Name" \
      2> /dev/null | jq -r '.result.records[]? | "  \(.ApexClass.Name)\t\(.Status)\t\(.ExtendedStatus // "")"'
  } > "$report"
  cat "$report"
}

abort_run() {
  local run_id="$1" file
  file="$(mktemp)"
  cat > "$file" << EOF
List<ApexTestQueueItem> items = [SELECT Id FROM ApexTestQueueItem WHERE ParentJobId = '$run_id' AND Status IN ('Holding', 'Queued', 'Preparing', 'Processing')];
for (ApexTestQueueItem item : items) { item.Status = 'Aborted'; }
update items;
System.debug('Aborted ' + items.size() + ' queue items.');
EOF
  if sf apex run --target-org "$ORG" --file "$file" --json > /dev/null 2>&1; then
    echo "Aborted the classes still queued in run $run_id."
  else
    echo "Could not abort run $run_id; the retry starts anyway."
  fi
  rm -f "$file"
}

# --code-coverage is needed when starting the run too: without it the CLI asks the org to
# skip coverage, and a new scratch org then reports 0% (run 6 on pull request #1).
# Runs one attempt. Returns 0 pass, 1 finished but not passing (or no result), 2 stalled.
attempt() {
  local n="$1" dir="$OUT/attempt-$1" start run_id counts now elapsed last_log=-60
  mkdir -p "$dir"
  start=$(date +%s)
  if ! sf apex run test --target-org "$ORG" --test-level RunLocalTests --code-coverage --json > "$dir/start.json" 2>&1; then
    jq -r '"Could not start the Apex test run: \(.name): \(.message)"' "$dir/start.json" 2> /dev/null \
      || echo "Could not start the Apex test run."
    return 1
  fi
  run_id=$(jq -r '.result.testRunId // empty' "$dir/start.json")
  if [ -z "$run_id" ]; then
    echo "The CLI returned no test run ID."
    return 1
  fi
  echo "$run_id" > "$dir/test-run-id.txt"
  echo "Attempt $n: test run $run_id started at $(date -u +%H:%M:%SZ)."

  while :; do
    counts=$(queue_counts "$run_id")
    now=$(date +%s)
    elapsed=$((now - start))
    if queue_finished "$counts"; then
      echo "Attempt $n: the queue finished after $(mmss "$elapsed"): $counts"
      break
    fi
    if [ "$elapsed" -ge $((STALL_MINUTES * 60)) ]; then
      echo "::warning::Attempt $n: the Apex test run stalled. It had not finished after $(mmss "$elapsed")."
      write_stall_report "$run_id" "$elapsed" "$dir/stall-report.txt"
      abort_run "$run_id"
      summary "- Attempt $n: test run stalled after $(mmss "$elapsed"). See stall-report.txt in the apex-results artifact."
      return 2
    fi
    if [ $((elapsed - last_log)) -ge 60 ]; then
      echo "Attempt $n: $(mmss "$elapsed") elapsed, queue: ${counts:-not visible yet}"
      last_log=$elapsed
    fi
    sleep "$POLL_SECONDS"
  done

  # The queue is done: fetch the finished result. Exit code 100 means failed tests,
  # which the checker below reports, so the CLI's code is not used.
  sf apex get test --target-org "$ORG" --test-run-id "$run_id" --code-coverage \
    --result-format human --output-dir "$dir" || true
  local result
  result=$(ls "$dir"/test-result-707*.json 2> /dev/null | grep -v codecoverage | head -n 1 || true)
  if [ -z "$result" ]; then
    echo "::error::Attempt $n: the run finished but no result file was written."
    return 1
  fi
  if node "$HERE/check-apex-result.js" "$CLASSES_DIR" "$result"; then
    summary "- Attempt $n: $(jq -r '"\(.summary.testsRan) ran (\(.tests | length) test methods, \(.setup | length) test setup methods), outcome \(.summary.outcome)"' "$result")."
    return 0
  fi
  summary "- Attempt $n: finished, but not every expected test ran and passed."
  return 1
}

summary "### Apex tests"
for n in $(seq 1 "$MAX_ATTEMPTS"); do
  attempt "$n"
  rc=$?
  case "$rc" in
    0)
      if [ "$n" -gt 1 ]; then
        echo "::warning::RETRY USED: attempt 1 stalled; attempt $n passed. See apex-results/attempt-1/stall-report.txt."
        summary "- A retry was used because attempt 1 stalled."
      else
        summary "- No retry was needed."
      fi
      exit 0
      ;;
    1)
      echo "::error::Apex tests did not pass on attempt $n. Only a stall is retried, never a failed test."
      exit 1
      ;;
    2)
      if [ "$n" -lt "$MAX_ATTEMPTS" ]; then
        echo "::warning::RETRY: attempt $n stalled. Starting the whole Apex test run once more (attempt $((n + 1)) of $MAX_ATTEMPTS)."
        summary "- RETRY: starting attempt $((n + 1)) because attempt $n stalled."
      fi
      ;;
  esac
done
echo "::error::The Apex test run stalled on all $MAX_ATTEMPTS attempts."
summary "- Failed: every attempt stalled."
exit 1
