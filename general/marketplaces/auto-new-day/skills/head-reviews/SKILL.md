---
name: head-reviews
description: Flow for the head-reviews bucket (a shared library with no PR, or your open PR that uses it, reviewed once per commit). Launched by the auto-new-day sweep, not typed by hand. It runs the profile's bucket_skills["head-reviews"] worker with the args unchanged. The worker skill does the review.
argument-hint: '[--worker <slash>] <worker args>'
---

# head-reviews flow

Worker mode only. Follow [`../../references/flow-worker.md`](../../references/flow-worker.md) (`~/marketplaces/auto-new-day/references/flow-worker.md`) with bucket `head-reviews`.
