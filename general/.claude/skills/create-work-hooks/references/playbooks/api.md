# Playbook: API changes

**Main proof (always, light tier too):** call the changed endpoint in a test environment and show the request and response. If no test environment is reachable, run the service locally (or its tests) and call it there.

**Full checks:**
1. Spec: find the API spec (OpenAPI/Swagger in the repo, a published spec URL, or the client library). Every changed field, status code and path must match it. Code that disagrees with the spec is a defect unless the ticket changes the spec too.
2. Docs: for third-party APIs, read the current vendor docs (Context7 or the vendor site) for each endpoint touched, and confirm auth, pagination, rate limits and error shapes are handled as documented.
3. Behavior: call the endpoint with a normal request, an invalid one, and the edge case the ticket is about. Compare status codes and bodies with the spec.
4. Compatibility: removed or renamed fields, new required fields and changed types break existing callers. Search for callers in the tree and flag any break.
5. Logs: after the call, check the service's logs or traces for errors the response hid.

**Skip only when** the endpoint can't be reached and can't run locally. Say why, and lean on the spec check and the tests.
