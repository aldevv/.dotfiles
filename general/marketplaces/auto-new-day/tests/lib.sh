#!/usr/bin/env bash
# Shared asserts for tests/*_test.sh. Source it, call assert_* and finish.
set -uo pipefail
export TZ=UTC
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SCRIPTS="$(cd "$TESTS_DIR/../scripts" && pwd)"
FIXTURES="$TESTS_DIR/fixtures"
FAILS=0

assert_eq() {
  local name="$1" want="$2" got="$3"
  if [ "$want" = "$got" ]; then echo "ok   $name"; return; fi
  echo "FAIL $name"; echo "  want: $want"; echo "  got:  $got"
  FAILS=$((FAILS + 1))
}

assert_golden() {
  local name="$1" golden="$2" got_file="$3"
  if diff -u "$golden" "$got_file" >/dev/null; then echo "ok   $name"; return; fi
  echo "FAIL $name (diff golden vs got)"; diff -u "$golden" "$got_file" | head -40
  FAILS=$((FAILS + 1))
}

scratch() { mktemp -d "${TMPDIR:-/tmp}/and-test.XXXXXX"; }

finish() {
  [ "$FAILS" = 0 ] && { echo "PASS $(basename "$0")"; exit 0; }
  echo "FAILED $(basename "$0"): $FAILS"; exit 1
}
