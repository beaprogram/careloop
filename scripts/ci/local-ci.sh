#!/usr/bin/env bash
# Runs the same static checks as the CI "static" and "relay" jobs, locally.
# Usage: scripts/ci/local-ci.sh
set -euo pipefail
cd "$(dirname "$0")/../.."
echo "== Prettier";       npm run --silent prettier:verify
echo "== ESLint";         npm run --silent lint
echo "== Jest";           npx sfdx-lwc-jest -- --coverage
echo "== Code Analyzer";  mkdir -p .code-analyzer && sf code-analyzer run --workspace force-app --rule-selector Recommended --severity-threshold 2 --output-file .code-analyzer/results.json
echo "== recall-relay";   (cd recall-relay && mvn -q -B test)
echo "All local CI checks passed."
