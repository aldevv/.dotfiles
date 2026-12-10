---
name: inreview-others
description: Flow for the inreview-others bucket (teammate PRs waiting on your review). Launched by the auto-new-day sweep, not typed by hand. It runs the profile's bucket_skills["inreview-others"] worker with the args unchanged. The worker skill does the review.
argument-hint: '[--worker <slash>] <worker args>'
---

# inreview-others flow

Worker mode only. Follow [`../../references/flow-worker.md`](../../references/flow-worker.md) (`~/marketplaces/auto-new-day/references/flow-worker.md`) with bucket `inreview-others`.
