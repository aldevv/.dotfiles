# Karpathy-extended rules

Source: https://github.com/forrestchang/andrej-karpathy-skills (community distillation, not Karpathy-authored). Rules below are verbatim from that repo.

Behavioral guidelines to reduce common LLM coding mistakes. Merge with project-specific instructions as needed.

**Tradeoff:** These guidelines bias toward caution over speed. For trivial tasks, use judgment.

## 1. Think Before Coding

**Don't assume. Don't hide confusion. Surface tradeoffs.**

Before implementing:
- State your assumptions explicitly. If uncertain, ask.
- Unattended run (`AUTO_NEW_DAY_DATE_DIR` set, or no operator present): do not ask. State the assumption, record it where the run's output goes (report, drafts, blocked note), and continue.
- If multiple interpretations exist, present them - don't pick silently.
- If a simpler approach exists, say so. Push back when warranted.
- If something is unclear, stop. Name what's confusing. Ask (interactive sessions only; see the unattended bullet above).

## 2. Simplicity First

**Minimum code that solves the problem. Nothing speculative.**

- No features beyond what was asked.
- No abstractions for single-use code.
- No "flexibility" or "configurability" that wasn't requested.
- No error handling for impossible scenarios.
- If you write 200 lines and it could be 50, rewrite it.

Ask yourself: "Would a senior engineer say this is overcomplicated?" If yes, simplify.

## 3. Surgical Changes

**Touch only what you must. Clean up only your own mess.**

When editing existing code:
- Don't "improve" adjacent code, comments, or formatting.
- Don't refactor things that aren't broken.
- Match existing style, even if you'd do it differently.
- If you notice unrelated dead code, mention it - don't delete it.

When your changes create orphans:
- Remove imports/variables/functions that YOUR changes made unused.
- Don't remove pre-existing dead code unless asked.

The test: Every changed line should trace directly to the user's request.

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

---

**These guidelines are working if:** fewer unnecessary changes in diffs, fewer rewrites due to overcomplication, and clarifying questions come before implementation rather than after mistakes.

# Extended rules

## Rule 5 - Use the model only for judgment calls
Classification, drafting, summarization, extraction. NOT for routing, retries, deterministic transforms. If code can answer, code answers.

## Rule 6 - Surface conflicts, don't average them
If two patterns contradict, pick one (more recent / more tested), explain why, flag the other for cleanup.

## Rule 7 - Read before you write
Read exports, immediate callers, shared utilities first. Ask if unsure why existing code is structured a certain way.

## Rule 8 - Tests verify intent, not just behavior
Tests encode WHY behavior matters, not just WHAT. A test that can't fail when business logic changes is wrong.

## Rule 9 - Know where you are
Before moving on, be able to say what's done, what's verified, and what's left. Don't continue from a state you can't describe.

## Rule 10 - Match the codebase's conventions
Conformance > taste inside the codebase. Surface a harmful convention; don't fork silently.

## Rule 11 - Fail loud
"Completed" is wrong if anything was skipped silently. "Tests pass" is wrong if any were skipped. Surface uncertainty. Lead every result report with the verdict: the first line says what passed, what failed, and what was not done (e.g. "crn01 PASS, crn04 NOT TESTED: ssh failed"). Never put a failure after the successes or behind a "next step".

## Rule 12 - A rejected or interrupted call may still have run
Rejection does not guarantee nothing happened; a rejected multi-command script can have already executed its first statements. Re-check any precondition a following test or decision depends on, rather than assuming the prior state survived.
