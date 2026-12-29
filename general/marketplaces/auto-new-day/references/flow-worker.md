# Worker mode (shared by the bucket flows)

A bucket flow (`/auto-new-day:inreview`, `inprogress`, `inreview-others`, `head-reviews`, `ready-to-merge`) only wraps the worker. The worker skill named in the profile's `bucket_skills[<bucket>]` does the domain work and owns the closing block.

## 1. Pick the worker

1. `--worker <slash>` in the args wins. The sweep passes it when it already routed the item by label (map form below), so a replayed plan runs the same worker. Remove `--worker <slash>` from the args.
2. Else read the active profile, same order as the engine: `$AUTO_NEW_DAY_PROFILE`, else `~/.config/auto-new-day/profile.json`, else the plugin's `profiles/default.json`.

```bash
ROOT="${CLAUDE_PLUGIN_ROOT:-$HOME/marketplaces/auto-new-day}"
for p in "${AUTO_NEW_DAY_PROFILE:-}" "$HOME/.config/auto-new-day/profile.json" "$ROOT/profiles/default.json"; do
  [ -n "$p" ] && [ -f "$p" ] && { PROFILE="$p"; break; }
done
jq -r --arg b "<bucket>" '.bucket_skills[$b] // empty | if type == "object" then .default else . end' "$PROFILE"
```

A value is a plain string (that skill) or the map form `{ "default": "<skill>", "by_label": [ { "match": "<regex>", "skill": "<skill>" } ] }`. With the map form and no `--worker`, use `default`. When the bucket has no entry, `inreview`, `inprogress` and `inreview-others` fall back to `/auto-new-day:impl`. `ready-to-merge` and `head-reviews` have no fallback: print one line saying the profile sets no skill for the bucket and stop.

If the worker resolves to this same flow, stop with one line: the profile points the bucket at its own flow, which would loop.

## 2. Run it

Invoke the worker with the Skill tool: the skill name without the leading `/`, and the remaining args exactly as given (same order, same flags, nothing added or dropped). Then follow the worker's own instructions to the end. Add no rules, steps or report of your own on top: the worker's contract (local-only, no questions, its closing block) is the whole run.
