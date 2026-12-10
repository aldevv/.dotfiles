#!/usr/bin/env bash
# Run every tests/*_test.sh; exit non-zero if any fails.
set -uo pipefail
dir="$(cd "$(dirname "$0")" && pwd)"
failed=()
for t in "$dir"/*_test.sh; do
  [ -f "$t" ] || continue
  echo "== $(basename "$t")"
  bash "$t" || failed+=("$(basename "$t")")
done
if [ "${#failed[@]}" -gt 0 ]; then
  echo "FAILED: ${failed[*]}"
  exit 1
fi
echo "ALL PASS"
