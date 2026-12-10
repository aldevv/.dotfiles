# Karpathy-extended rules (general)

Source: https://github.com/forrestchang/andrej-karpathy-skills (community distillation, not Karpathy-authored). Rules below are verbatim from that repo, split by scope. Code-only rules (simplicity, surgical changes, read before write, tests, conventions) live in `karpathy-code.md`, which loads when a source file is touched.

## 1. Think Before Coding

**Don't assume. Don't hide confusion. Surface tradeoffs.**

Before implementing:
- State your assumptions explicitly. If uncertain, ask.
- Unattended run (`AUTO_NEW_DAY_DATE_DIR` set, or no operator present): do not ask. State the assumption, record it where the run's output goes (report, drafts, blocked note), and continue.
- If multiple interpretations exist, present them - don't pick silently.
- If a simpler approach exists, say so. Push back when warranted.
- If something is unclear, stop. Name what's confusing. Ask (interactive sessions only; see the unattended bullet above).

## 4. Goal-Driven Execution

**Define success criteria. Loop until verified.**

Transform tasks into verifiable goals:
- "Add validation" → "Write tests for invalid inputs, then make them pass"
- "Fix the bug" → "Write a test that reproduces it, then make it pass"
- "Refactor X" → "Ensure tests pass before and after"

For multi-step tasks, state a brief plan:
```
1. [Step] → verify: [check]
2. [Step] → verify: [check]
3. [Step] → verify: [check]
```

Strong success criteria let you loop independently. Weak criteria ("make it work") require constant clarification.

## Rule 6 - Surface conflicts, don't average them
If two patterns contradict, pick one (more recent / more tested), explain why, flag the other for cleanup.

## Rule 9 - Know where you are
Before moving on, be able to say what's done, what's verified, and what's left. Don't continue from a state you can't describe.

## Rule 11 - Fail loud
"Completed" is wrong if anything was skipped silently. "Tests pass" is wrong if any were skipped. Surface uncertainty. Lead every result report with the verdict: the first line says what passed, what failed, and what was not done (e.g. "crn01 PASS, crn04 NOT TESTED: ssh failed"). Never put a failure after the successes or behind a "next step".

## Rule 12 - A rejected or interrupted call may still have run
Rejection does not guarantee nothing happened; a rejected multi-command script can have already executed its first statements. Re-check any precondition a following test or decision depends on, rather than assuming the prior state survived.
