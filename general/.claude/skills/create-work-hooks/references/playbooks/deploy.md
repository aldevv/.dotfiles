# Playbook: deploy and infrastructure changes

**Main proof (always, light tier too):** render what will actually ship (the CI template or values job output, `helm template`, `terraform plan`) and show the changed values.

**Full checks:**
1. Verify the effective value, not the source you edited: read the rendered artifact from CI. Source config and shipped config often differ (value precedence, generated files).
2. Diff against what is deployed now (the live manifest, the current plan) and explain every difference.
3. Confirm every target that picks this up: which hosts, clusters or environments, and whether a deploy triggers from a merge or only from a tag.
4. Read the health or smoke check the deploy runs, and confirm the change can pass it.
5. Never deploy or sync anything yourself. Read-only evidence only.

**Skip only when** nothing renders outside a deploy. Then say so and point at the CI job that will show it.
