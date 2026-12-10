---
name: ready-to-merge
description: Flow for the ready-to-merge bucket (your approved PRs). Launched by the auto-new-day sweep in the AUTO-ready-to-merge window (rtm-window.sh skill mode), not typed by hand. It sets the wait-for-my-approval rules, then runs the profile's bucket_skills["ready-to-merge"] skill, which lists the PRs and does the merge work.
argument-hint: '[<skill slash invocation>]'
---

# ready-to-merge flow

Ready-to-merge window opened by the morning sweep. List what is ready, then wait. Never merge a PR, cut or edit a release, push, or move or reassign a ticket on your own: do each only after I type that exact action in this window (for example merge it, or release it). A gate hook blocks those commands until I do; never try to get around it.

These rules hold for the whole session, including every step of the skill below and every later turn.

## Run the skill

- Args given: they are the skill's slash invocation (`rtm-window.sh` passes its `--skill` value). Use them as is.
- No args: resolve the skill per [`../../references/flow-worker.md`](../../references/flow-worker.md) (`~/marketplaces/auto-new-day/references/flow-worker.md`) with bucket `ready-to-merge`.

Invoke it with the Skill tool (name without the leading `/`, any following words as its args), and follow it under the rules above.
