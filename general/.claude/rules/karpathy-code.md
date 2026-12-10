---
paths:
  - "**/*.{go,py,ts,tsx,js,jsx,sh,bash,zsh,rs,lua,rb,java,kt,c,cc,cpp,h}"
---

# Karpathy-extended rules (code)

Source: https://github.com/forrestchang/andrej-karpathy-skills (community distillation, not Karpathy-authored). Rules below are verbatim from that repo, split by scope. General rules live in `karpathy-extended.md`.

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

## Rule 5 - Use the model only for judgment calls
Classification, drafting, summarization, extraction. NOT for routing, retries, deterministic transforms. If code can answer, code answers.

## Rule 7 - Read before you write
Read exports, immediate callers, shared utilities first. Ask if unsure why existing code is structured a certain way.

## Rule 8 - Tests verify intent, not just behavior
Tests encode WHY behavior matters, not just WHAT. A test that can't fail when business logic changes is wrong.

## Rule 10 - Match the codebase's conventions
Conformance > taste inside the codebase. Surface a harmful convention; don't fork silently.

**These guidelines are working if:** fewer unnecessary changes in diffs, fewer rewrites due to overcomplication, and clarifying questions come before implementation rather than after mistakes.
