# Autonomous-drive rules

## Drive to a checked stopping point
**Scope: interactive runs the operator started.** Unattended runs (`AUTO_NEW_DAY_DATE_DIR` set, or a dispatched window) do not use this rule; they rely on `/goal` and the loop caps in their own skill to decide when to stop.

Autonomous drive is active when any of:
- Campaign file has `autonomous: true` frontmatter and `status: active`
- User said "continue", "keep going", "don't stop", "drive until done", "make sessions longer", or "until you are done"
- `/loop`, `/daemon`, or `/citadel:do continue` started the work in an interactive session

When it starts, name the stopping check: a `/goal <verifiable condition>` or a concrete check (tests green, the listed items done, the report rendered). Keep working until that check passes, a circuit breaker fires, or the user interrupts. Circuit breakers:
- 3+ consecutive failures on the same approach
- a fundamental architectural conflict
- a gate that stays red across two fix cycles

A strategy change is not a stopping point: make it and keep going. After each commit, the next text names the next bounded action; one-sentence status updates are fine. When the check passes, stop and report against it.
