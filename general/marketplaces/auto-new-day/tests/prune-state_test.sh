#!/usr/bin/env bash
# prune-state.sh: dry run changes nothing; real run gzips 7d+ logs, deletes 30d+
# logs, keeps every other dates/ file, and moves past-month closed-windows entries.
source "$(dirname "$0")/lib.sh"

S=$(scratch)
trap 'rm -rf "$S"' EXIT
for d in 2026-01-10 2026-02-01 2026-02-12; do
  mkdir -p "$S/dates/$d/logs" "$S/dates/$d/dispatch"
  echo log >"$S/dates/$d/logs/a.log"; echo log >"$S/dates/$d/logs/b.log"
  echo '{}' >"$S/dates/$d/dispatch/X.json"
done
cp "$FIXTURES/prune/closed-windows.md" "$S/"
echo '{}' >"$S/state.json"
prune() { "$SCRIPTS/prune-state.sh" --state-dir "$S" --today 2026-02-15 "$@"; }

before=$(find "$S" -type f | sort | xargs md5sum)
prune --dry-run | sed "s#$S#STATE#g" >"$S.dry"
assert_golden "dry-run plan" "$FIXTURES/prune/expected-dry-run.txt" "$S.dry"
rm -f "$S.dry"
assert_eq "dry-run changes nothing" "$before" "$(find "$S" -type f | sort | xargs md5sum)"

prune >/dev/null
assert_eq "30d+ logs deleted, other files kept" "no-logs X.json" \
  "$([ -d "$S/dates/2026-01-10/logs" ] && echo logs || echo no-logs) $(ls "$S/dates/2026-01-10/dispatch")"
assert_eq "7d+ logs gzipped" "a.log.gz b.log.gz" "$(ls "$S/dates/2026-02-01/logs" | xargs)"
assert_eq "recent logs untouched" "a.log b.log" "$(ls "$S/dates/2026-02-12/logs" | xargs)"
assert_eq "current month stays in closed-windows.md" "2" "$(wc -l <"$S/closed-windows.md" | tr -d ' ')"
assert_eq "past months rotated with their detail lines" "2 2" \
  "$(wc -l <"$S/closed-windows/2025-12.md" | tr -d ' ') $(wc -l <"$S/closed-windows/2026-01.md" | tr -d ' ')"
assert_eq "second run has nothing to do" "" "$(prune --dry-run)"

prune --gzip-days 40 >/dev/null 2>&1
assert_eq "gzip-days > delete-days exits 2" "2" "$?"
"$SCRIPTS/prune-state.sh" --state-dir "$S/missing" >/dev/null 2>&1
assert_eq "missing state dir exits 2" "2" "$?"

finish
