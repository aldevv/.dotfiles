# Playbook: dependency changes

**Main proof (always, light tier too):** install the new dependency set cleanly (locally or in this branch's CI job) and show the resolved versions.

**Full checks:**
1. The versions the app runs with match what was tested: if deploys install from a different file than CI (for example the package metadata instead of a lock or requirements file), check the pins that matter are in the file deploys use.
2. Breaking changes: for each major bump, read the changelog or migration guide and confirm the code was updated for it.
3. API use: grep the code for calls into each bumped library and check they still exist with the same signature.
4. Sibling repos: compare pins with repos that already run the same versions in production.
