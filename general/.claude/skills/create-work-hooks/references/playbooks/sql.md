# Playbook: SQL changes

**Main proof (always, light tier too):** run the changed SQL against a disposable copy of the target database (a clone, a scratch schema or a local container), never the live one, and show the output.

**Full checks:**
1. Deploy every changed object to the copy and confirm it compiles: views select, procedures call, tables accept the expected rows.
2. Query real rows: row counts, a sample of the rows the change targets, and the edge rows the ticket names (nulls, duplicates, late-arriving data).
3. Compare with the current definition: run old and new side by side on the same data and explain every difference. A difference the ticket doesn't ask for is a defect.
4. Check consumers: grep the tree for views, jobs and reports that read the changed object, and confirm their columns and types still line up.
5. For migrations, run the rollback too and confirm it leaves the copy as it was.

**Skip only when** no database copy can be made from this machine. Then say so and fall back to the CI SQL lint or test job for this branch.
