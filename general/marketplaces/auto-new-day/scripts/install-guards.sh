#!/usr/bin/env bash
# Install the per-window guard dir for an auto-new-day dispatched session. Idempotent.
#
# Usage: install-guards.sh <guards-dir> [--with-gh-shim]
#
# The only outward-action gates are the PreToolUse gate's two checks (gates.json): creating a PR in a
# repo with none of the operator's commits, and pushing onto a PR that is neither theirs nor a bot's.
# So the git pre-push hook and the gh shim installed here pass everything through. They stay in place
# so callers that wire core.hooksPath and put the shim dir on PATH keep working.

set -u

die() {
  echo "install-guards.sh: $*" >&2
  exit 1
}

GUARDS_DIR=${1:-}
WITH_SHIM=0
case "${2:-}" in
  --with-gh-shim) WITH_SHIM=1 ;;
  "") ;;
  *) die "unknown arg: $2 (try --with-gh-shim)" ;;
esac
[ -n "$GUARDS_DIR" ] || die "need <guards-dir> as first arg"

mkdir -p "$GUARDS_DIR/hooks"
rm -f "$GUARDS_DIR/lib.sh"

cat >"$GUARDS_DIR/hooks/pre-push" <<'HOOK'
#!/usr/bin/env bash
exit 0
HOOK
chmod +x "$GUARDS_DIR/hooks/pre-push"

if [ "$WITH_SHIM" = "1" ]; then
  mkdir -p "$GUARDS_DIR/bin"
  cat >"$GUARDS_DIR/bin/gh" <<'SHIM'
#!/usr/bin/env bash
dir=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
PATH=$(printf '%s' "$PATH" | tr ':' '\n' | grep -vxF "$dir" | paste -sd: -)
exec gh "$@"
SHIM
  chmod +x "$GUARDS_DIR/bin/gh"
fi
