# Playbook: application code changes

**Main proof (always, light tier too):** run the code path the change touches (its tests, or the command itself against a test environment) and show the output.

**Full checks:**
1. Tests: run the repo's test command, or read this branch's CI test jobs and the commit they ran on. Note which changed paths no test covers.
2. Run it for real when possible: the CLI with realistic arguments, the job against test data, the service locally. Show what it wrote or returned.
3. Edge cases the ticket names, plus the failure path (bad input, missing data, a dependency down).
4. Runtime evidence for code already deployed somewhere: logs and traces from the test environment.
