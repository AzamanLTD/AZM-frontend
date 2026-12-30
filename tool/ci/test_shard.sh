#!/usr/bin/env bash
# Keep the original shard assignment. The Linux tester crashed during shutdown
# when these two full application suites overlapped in the coverage runner.
# Run each in its own process. A crash or failed assertion still fails the job.
set -euo pipefail
ordinary=()
isolated=()
while IFS= read -r file; do
  case "$file" in
    test/labs/settings_labs_entry_test.dart|test/launch/launch_router_test.dart)
      isolated+=("$file") ;;
    *) ordinary+=("$file") ;;
  esac
done < "$1"

mkdir -p coverage
reports=()
for file in "${isolated[@]}"; do
  report="coverage/$(basename "$file" .dart).info"
  flutter test --coverage --coverage-path="$report" --concurrency=1 "$file"
  test -s "$report"
  reports+=("$report")
done
if (( ${#ordinary[@]} )); then
  flutter test --coverage "${ordinary[@]}"
  test -s coverage/lcov.info
else
  : > coverage/lcov.info
fi
# LCOV allows multiple records per source. Preserve every execution count.
for report in "${reports[@]}"; do
  cat "$report" >> coverage/lcov.info
done
test -s coverage/lcov.info
