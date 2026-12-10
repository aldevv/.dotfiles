# Playbook: CI pipeline changes

**Main proof (always, light tier too):** the pipeline for this commit (or a CI lint of the merged config, if the platform's lint is read-only) shows the changed jobs and their result.

**Full checks:**
1. Every new or changed job ran and passed on this branch, or the reason it can't run here is clear (for example, it only runs on tags).
2. Templates and includes resolve: the job extends a template that exists, with the inputs it needs.
3. Compare with sibling repos that run the same job: same template, same stage, same variables.
4. Nothing that used to run stopped running (a renamed job, a broken rule), unless the ticket asks for it.
