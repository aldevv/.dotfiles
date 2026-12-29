# add-comment usage log

Real comments posted via this skill, deduplicated with use counts. The skill
reads this file before drafting so voice stays consistent and overused phrasings
are visible. After every successful post, the chosen text is recorded here via
`scripts/record_example.py` — same comment text in the same category just bumps
the `(×N)` counter rather than adding a duplicate line.

The seed entries below are the original voice training examples; live posts
increment from there.

## Answers

### Replies — agreeing or already done

- done. (×232)
- good catch, will fix. (×1)
- fixed. (×12)
- done (×19)
- fixed. same `resolveOrderAndItemNames` path on refund. (×1)
- fixed. uses escapeQueryValue now. (×1)
- fixed. `resolveOrderAndItemNames` does an api lookup by `OrderID`, no `DisplayName` dependency. (×1)
- deleted. (×2)
- moved to helpers.go. (×1)
- fixed (×2)
- fixed. no longer seeded from public data. (×1)
- added `codes.AlreadyExists` (×1)
- yes, only when we can't read `ORDER_ITEMS`. dropped the skip so it just fails now. (×1)
- I cleaned those up (×1)
- yep, is a user held credential, so i chose `API_TOKEN`. (×1)
- added a comment (×1)
- done, moved the token calc inside `ListOrderItemsPage`. (×1)
- done. switched it to `logo.svg`, traced from the official mark (the apple-touch png) since <vendor> doesn't publish a square svg. (×1)
- done. stripped the xml decl, doctype and potrace metadata; square viewBox only now. (×1)
- you're right. done (×1)
- routed `resolveScheme` through the shared `IsNativeURL` instead of a TODO, so the three detectors agree and a native url resolves to `postgres` there now. (×1)
- done, folded `IsNativeURL` and `URLDatabase` into one `ParseNativeURL` pass. (×1)
- will narrow the title to postgres and link the mysql follow-up. (×1)
- done. mysql opt-in is the follow-up pr. (×1)
- done. placeholder values carrying `;`/`{`/`}`/`=` get rejected now so they can't inject keywords. a whole-url-in-one-var still works. (×1)
- yeah. when i rebase the follow-up i'll thread both `operation` and `idempotencyKey` through together so the prefix fix doesn't get dropped. (×1)
- fixed. the table and column operands use `|identifier` now, and the check queries drop `UPPER()` so they match the exact quoted names. same in `docs/mysql.md`. (×1)
- added a `|keyword` renderer (letters, digits, single spaces only), so `ORDER BY` renders intact and injection is rejected. example uses it now. (×1)
- fixed. the opt-in now needs at least one validation query, vars-checks them, and requires `no_transaction: true` on ddl engines. (×1)
- fixed. postgres stays default-on by engine (unchanged from the earlier pr), only mysql needs the opt-in now. (×1)
- ok (×1)
- documented it. (×1)
- good catch. it's bounded though: `authFatal` has a 5 min TTL (`authFatalTTL`), so even when `Cleanup` never runs the terminal cache self-expires and a since-fixed credential recovers on the next run. the TTL exists for exactly this case. (×1)
- done, switched to `store.Open` which reads the v3 format too. good catch. (×1)
- done, the zstd path is gone now, reads through the shared store. (×1)
- is true, the early catch ran before `wrapClientError` so it came back `codes.Unknown`. routed both 409 sites through the wrapper now so they carry `codes.AlreadyExists` (×1)
- done, switched both to `B`. (×1)
- now returns the error on 404 (×1)
- done. `pending_delete` shows as inactive, not deleted, since the order can still be restored in the grace period. the raw status goes in the details. (×1)
- on purpose, it's what cancel wrote before and what `CreateOrder` gives new orders. added a line. `ReadOnly` follow-up sounds good. (×1)
- agreed, leaving it for a follow-up. (×1)
- done. it double-prefixes now since `fetchReport` already adds `myapp:`, same as the json builders. (×1)
- added a note on the struct that it assumes one import per process. no map since nothing overlaps imports today. (×1)
- agreed, leaving it. (×1)
- thanks for checking it. (×1)
- dropped the cache config. (×1)
- dropped the bare `config_ref` and documented the explicit allowlist entry. (×1)
- done. <repo> <mr> needs its override renamed from `integration-tests` to `integration-tests-v2`, otherwise the new rule skips it (×1)
- fixed it, the cache is keyed by job ID now and keeps the last 2. (×1)
- done, it skips the change call when nothing changed. two differences: the email compare is exact since <vendor> keeps case, so a case-only change is a real change. phone compares `phone_digits` instead of `formatted`, which carries the country code. kept the docs tip, the ui still re-runs the action until the value shows up on the next fetch. (×1)
- confirmed, `GET /users/{id}` returns deactivated users without a flag, only an unknown id 404s. so `Get` marks them inactive. added a deactivated case to `TestUsersGet` too. (×1)
- done, an empty job ID skips the cache now. the queue lib also fails a job with no ID (`ErrNoJobID` in the worker package), so it shouldn't happen. (×1)
- dropped them. the endpoint comes from the region now and `base-url` is a hidden cli-only override. (×1)
- opened <link> (×1)
- fixed it here instead of a follow-up. (×1)
- done, `<helper>` takes path segments now. kept `url.PathEscape` on the id since `JoinPath` won't escape a `/` inside a segment. (×1)
- fixed the comment. (×1)
- done. also noted in the docs that a deleted record waits for the full sync. (×1)
- done, both. (×1)
- agreed, will confirm on a live tenant before provisioning goes on. (×1)
- yep, will map them once a live tenant shows the keys. (×2)
- you're right, dropped it. <link> (×1)
- 5 at a time now, with retries per call. skipped the cache. (×1)
- yep, done. (×1)
- dropped them. leaving them out gives the same response as sending false. (×1)
- sorry, following the pattern I shouldn't have changed this, reverted it (×1)
- lock's back, with a concurrency test. it only covers one process so the one-change-per-user note is back in the docs too. (×1)
- items are cached in the session store and served 500 per page now, and grants come from the paged list endpoint. (×1)
- <action> is behind an opt-in flag now, off by default until we confirm it on a live tenant. added the <limitation> note too. (×1)
- it's there to check the <api> login and the <permission> permission, added a comment. `Validate` also hits <endpoint> now. (×1)
- done, create returns the account and password even when the read-back fails or comes back empty. (×1)
- bumped to <version>. the body line still needs a refresh (×1)
- removed it. (×1)
- done. checked the other 5 on a tenant, the sync passes with just those granted (×1)
- fixed, `getUrl` sprintfs the whole path so i doubled the `%` in the escaped id instead. (×1)
- done, reworded the comment too. (×1)
- <doc section> accepts either now. (×1)
- yep, <link> was the fix for this and it's merged, so this isn't blocked on <service> anymore. dropping the <check>. (×1)
- it merges. diffed `<GetObject>` before and after a grant on a test object, only `<Field>` changed and the rest stayed. revoke put it back as it was. reworded the comment to what we send. (×1)
- reworded to what the `<DeleteThing>` page says and linked it. (×1)
- agreed, holding this until we bump the dependency to the version with the feature. there's no bump PR for it yet. (×1)
- yeah, a gate has to exclude those tenants too. (×1)
- agreed, will bring the gate to the owning team. (×1)
- good catch, adding both to the rollout plan. (×1)
- yep, whichever merges second adds the `false` (×1)
- agreed, opened <link> for the field + mapping. it's a draft until the release with the flag is out. (×1)
- nice, that matches. still asking the customer to run the query first. (×1)
- done, put the warning in the checkbox label. (×1)
- went with the first one. with `<flag>` on, only active items count toward the last one now, so removing the last visible one clears access and the inactive one stays assigned. flag off works like before. (×1)
- you're right, dropped the loop and the jitter. now it just returns the retryable code on the conflict and the sdk retries it. (×1)
- went with your second option, dropped the sleep. the conflict just returns the retryable code now and the sdk re-run re-reads state. (×1)
- the jitter's gone now, so the guard went with it. (×1)
- will add that test with the dependency bump so it pins the key against the real package. it merges after the other PR either way. (×1)
- closing, <customer> is hosted. (×1)
- right, it doesn't. the `<field>` comment now scopes it to self-hosted. (×1)
- added the note. the gate stays after <pr>, so the note stays too. (×1)

### Replies — pushback

- i'd keep this one. nil just means the item doesn't exist (the api returns 200 empty), and the same missing item often shows up across lots of order rows, so caching it saves a bunch of calls. callers already skip on nil anyway. (×1)
- `W` is the web user, easy to mix up with `S`. `loginDisabled` is the `S`-only flag per the [docs](<link>). (×1)
- checked. the http client's retry.go doesn't unwrap `ErrIgnored`, so a 404 on update_order still fails. confirmed against the mock. (×1)
- pause/resume is not in the client because the API doesn't expose it (×1)
- Couldn't find a 400 in the OpenAPI, so I kept 409 and just expanded the message to cover self / last admin / bulk. (×1)
- new success_condition catches it. so it works as is (×1)
- not a blocker, the runtime has no web crypto. (×1)
- keeping math.random. the runtime has no web crypto. (×1)
- i think is ok to keep it, <vendor> caps the endpoint at 50 calls/min account-wide, and the response headers only warn us after we've already queued more requests. <link> (×1)
- looked closer at this and you're right, deleting it. the client's retry loop already retries `codes.Unavailable` with unlimited attempts by default and backs off using the real `*RateLimitInfo` (reset time, remaining count) instead of guessing, so the client-side pacer wasn't buying us anything for correctness. removed `WithRateLimiter` and the `options`/`WithRateLimit` plumbing around it. (×1)
- won't work here. `FieldsMutuallyExclusive` needs fields that aren't required, and it only checks the current group. it'd miss leftover oauth creds under api-key mode. (×1)
- I don't think it works in worker mode, the order in `Process`/`Retry` is rebuilt from just its `ResourceId` there, so a `regionId` on the payload is empty. `Id.Resource` is the only field we still get on that path, and encoding the region there re-keys every existing order. (×1)
- i added it. `DISTINCT` + `WITHIN GROUP` doesn't compile against `STRING_AGG`, but i dropped `DISTINCT` and it works. (×1)
- keeping `Warn` for visibility. (×1)
- intentional, postgres is the only engine i've verified this on. filed the mysql follow-up as <TICKET>. (×1)
- kept the behavior, added a comment that it leans on the postgres `check_queries` contract and shouldn't be generalized. (×1)
- intended postgres case, keeping it. the test name and the new code comment spell out the trade-off. (×1)
- added `limit`/`offset`. loud-failing the bare-array branch would change behavior. (×1)
- false positive i think. the generator only uses `dirname(entry)` to find `specs/`, it never opens the entry file. `specs/` is at the repo root in a standalone repo so the dir has to be `$PWD`. adding `src/` points it at `$PWD/src/specs/source` which doesn't exist. (×1)
- done, but kept `a.line_id`. `line.source_id` is the adjustment id, so it'd just repeat `adjustment_id`. (×1)
- the `adjustment.source_id` isnt the line id, `line.source_id` holds the `adj_id`, so I think we need the line table to get `line_id` (×1)
- didn't add an `account_type` check, but a 403 from the billing api now says the account isn't owned by the org (trial accounts never are) or the key is missing billing access. a 404 still comes back as is. (×1)
- yeah, known gap. without the org key, `Delete` and the pause/resume actions fail right away with an error naming `org-id` and `api-token`, so it's not silent. leaving the flags static for now. (×1)
- dropped the state check, it sets the value directly now. the user walk has to stay because every write command takes a username and the api can't look a user up by id. <link> (×1)
- workers can't read the space profile yet, so keeping `DescribeSpace` until the client supports it. (×1)
- same client gap as the spaces thread, workers can't read the profile yet. (×1)
- can't assert it from the probe. it runs through the cli and the local runner drops the response (`_, err = r.client.Update(...)` in `runner.go:194`). `Update` itself returns `Replaced` with the old item's id for own and inherited items, same id the import emits, and nothing for an untrusted item or no item. can add a go test that calls `Update` directly if you want it in ci. (×1)
- same client gap as the spaces thread. workers only get the id, type, name and parent (`types.d.ts` in the client), so the owner from `ListSpaces` can't reach them. keeping `DescribeSpace` until the client passes it through. (×1)
- task errors don't reach the caller as a gRPC code, the queue passes them back as a plain string. so i'd keep `fmt.Errorf` here. (×1)
- named regions come back even when disabled, so `requireDefaultRegion` already rejects them. <link> (×1)
- a `Failed` job can't be used and only delete + recreate fixes it, so linking it would report a job the user can't open. (×1)
- went with the comment, skipping busy entries wouldn't help since `<counter>` is 0 between pages. (×1)
- kept every 401 at Debug and fixed the comment. the error's returned and the http client already warns, so Error would report a bad credential twice. (×1)
- no <platform> PR. adding `<CatalogID>` also changes how every hosted sync is processed, so i'd rather put it in a follow-up for the platform side: <link>. self-hosted already picks it up. (×1)
- the second read is the post-write check, so it can't reuse the first. (×1)
- kept it: <vendor> says `<state_a>` and `<state_b>` records can't be used, only deleted and recreated. <link> (×1)
- the docs show write rejections as a 500 with `<field>`, so i'll narrow it once a live tenant shows a transient one. (×1)
- renamed to `<FindByXOrY>`. kept the <field> match since the create docs say <field> uniqueness is required.\n\n<link> (×1)
- left the group off, that's the <N>-entitlement cap from your earlier comment. the default is per <parent>, and a static entitlement can't mark a different default per <parent>, so `Revoke` stays. the default grant is `GrantImmutable` now. <link> (×1)
- kept it, <reviewer> asked for that return here. it's passed into `<field>` now instead of dropped. <link> (×1)
- keeping the error on purpose, skipping the <field> would blank the one the server has. a persistent 403 fails `List` too. (×1)
- capped at 7 days per <reviewer>'s thread, older changes come in with the next full sync. (×1)
- no filter in the api for "<state A>" or "<state B>", and the other filters would drop valid rows. test tenant is 27 records, 1 page, 3 matches. keeping the full scan for now <link> (×1)
- dropped the <tool> change. kept `<fn>`, main's lint is red on that line without it. (×1)

### New line comments — feedback

- could batch this with a GetManyJSON over the distinct ids before the loop. the old code was already doing that. (×1)
- same on the writes. one SetManyJSON after the loop, like ordersToStore. (×1)
- `null when not resolved` doesn't match the `pending column backfill` case. the object exists and the type is populated, only the column is missing. should say null only when the object itself is missing (pending table/view replication, or not found). (×1)
- the echo rule lives only here in the deferred branch. step 4 builds the json for resolved and resolved_fallback without restating it, and the terminal block at line 91 says "copy verbatim" but doesn't cover the preset-vs-label split. same input ends up with different output_mode shapes across runs. would help to state it once near the top and apply everywhere. (×1)
- echo rule only lives here in the deferred branch. step 4 and the line 91 terminal block don't restate the preset-vs-label split, so other statuses come out inconsistent across runs. (×1)
- the read error here gets swallowed and returns nil. the SetManyJSON below then writes only this page's tag for the folder, overwriting prior pages' cached tags, and `folder.Items` later emits an incomplete set silently. propagate the read error up instead. (×1)
- this `Delete` returns Unimplemented but the item isn't marked `ReadOnly`. mark it read-only or implement delete. same on tag.go:259. (×1)
- dropping the annotation here. empty today so nothing breaks, but rate-limit hints would get silently lost if they ever land. could pass it through `ListResult.Annotations`. (×1)
- checkout needs to run before setup-go, otherwise `go-version-file: go.mod` errors out once `if: false` flips. (×1)
- the lib caps batches at 50 per bucket id (`maxItemsPerBatch` in `batch/batcher.go:255`). the key is per-envType, so every label in one environment shares one bucket. <vendor> allows unlimited custom labels, so >50 in any env will fail the import. worth a code comment here calling out the cap as a known limitation. (×1)
- <vendor>'s Role enum is `[Admin, Billing, Developer, Editor, Viewer, Auditor]`. `Owner` isn't valid and three real values are missing. Fix the list. (<link>) (×1)
- if the caller passes `items: []`, `updateOrderHandler` still appends "items" to `updated`, so the guard passes but the PATCH goes out with an empty body and the api 400s per RFC 6902. Guard `len(ops)==0` here before `newPatchRequest`. (×1)
- `FEATURE_DELETE` and `FEATURE_ACTIONS` ship unconditionally, but Delete and the three actions all require the admin api. On oauth-only setups the UI shows buttons that 500 at invoke. Gate the flags on `AdminConfigured()` in `client.go`, or return `codes.Unimplemented` (×1)
- `POST /v1/transferContent` requires the `account.content.transfer` scope per <vendor>'s docs, separate from `account.read`. Since Delete calls it, existing users who only enabled `account.read` will 403 at Delete time. Add it here. (spec: <link>) (×1)
- delete idempotency never fires. the real not-found message is `could not find the target or you are unauthorized.` and none of the substrings match. add that string or key off `Extensions["errorClass"]`. (spec: <link>) (×1)
- this drains every page to find one email AND returns the wrong ID (v1 aggregator, not the v2 id the mutations need). one filtered v2 query fixes both. (spec: <link>) (×1)
- updating also needs the **domain manager** role. worth calling out near the warning at line 23. (spec: <link>) (×1)
- this drains every org's projects paginated to find one owner. fix is having `parentID` and return InvalidArgument otherwise. (×1)
- drop `none` here. createorder rejects it; it's still fine for the update action. (×1)
- `ListOrganizations` doesn't paginate. <vendor> supports it (max perPage=9000). cli delete fallback misses orgs past page 1 (<link>) (×1)
- same, `ListTeams` doesn't paginate. default page = 50, orgs with more teams lose them. <link> (×1)
- these all surface to the caller as codes.Unknown, and every other vendorsdk error in the client has the same problem. worth adding a MapAPIError helper next to IsAlreadyExistsError that unwraps *vendorsdk.APIError and returns the matching gRPC code (429 and 5xx as Unavailable, 403 as PermissionDenied, 400 as InvalidArgument, etc), then wrapping every vendorsdk call site with status.Error(MapAPIError(err), ...). (×1)
- these all surface to the caller as `codes.Unknown`, and every other `vendorsdk` error in the client has the same problem. worth adding a `MapAPIError` helper next to `IsAlreadyExistsError` that unwraps `*vendorsdk.APIError` and returns the matching gRPC code (`429` and `5xx` as `codes.Unavailable`, `403` as `codes.PermissionDenied`, `400` as `codes.InvalidArgument`, etc), then wrapping every `vendorsdk` call site with `status.Error(MapAPIError(err), ...)`. (×1)
- `parent_item` works in `tmpl:` but isn't a declared cel variable in the config loader, so `organization_id` here (and the static label at :177) fails `Validate` with `undeclared reference to 'parent_item'` and the import returns 0 rows. i built the branch and ran an import against the mock to confirm. `go build`/`go vet` won't catch this, only a run does. needs a cel-reachable org id, or derive `organization_id` another way. (×1)
- both `user` and `userAccount` register as handlers, so the lib's `getAuthDetails` picks the auth option nondeterministically (`options` flips between `NO_PASSWORD` and `RANDOM_PASSWORD`). (×1)
- `hostname` skips `quoteValue` here. `url.Parse` keeps `;` in the host, so `pg://...@host;SSLMODE=off:.../db` injects `SSLMODE=off` as a connection keyword. wrap it like the other fields. (×1)
- not sure this will work for a user in more than one org. `GET /api/1/users` looks account-wide, so the same user would dedupe to one row and only keep the last org's items. docs: <link> (×1)
- should `userName` allow more than 8-16 alphanumerics? the docs say it needs to match the email address, so it could contain any character an email can. <link> (×1)
- right now it lists every workspace again for each membership and key, with no caching, so a run makes a lot of extra api calls on bigger orgs. better to switch to the v2 loader and keep the workspace ids in a shared cache: save them in `workspaceLoader.List` and read them in `Items`. (×2)
- `CreateOrder` only sends `email`/`firstName`/`lastName`/`memberType`, but the form schema also offers `userKind` and `sendInvite`. `userKind` is a real create field, so setting it to `guest`/`embed` gets silently dropped, and `sendInvite` isn't a create param at all. could we wire `userKind` (and `isGuest`) in, or drop those two from the schema so it's not offering inputs that do nothing? <link> (×1)
- `*assigned.LastUpdated` is deref'd with no nil check (same at :509). <link> (×1)
- `README.md:44` still says `Full control` for quarantine, can you flip it to `Read/Write` there too? otherwise it disagrees with this line. (×1)
- `wrapError` drops the response body, so a CSRF-enabled setup now gets `403 Forbidden` instead of `CSRF nonce validation failed`, the string the README tells people to look for. could we carry `messages[].title` into the error? (×1)
- until `extend_data_disk_linux` exists in `/commands` this returns `undefined`, so linux machines quietly get no command. we'll need to create it in dev and prod before this ships. (×1)
- empty `os` falls back to windows here, but the backend's `OSType` falls back to the persona. a linux box with no `instance.osType` would get the windows plan and fail. could skip the command when `os` is empty instead? (×1)
- this should send a chat alert, it's a failure someone needs to see. same for the other early returns here (command not found, `CommandRun` failed). and i'd drop the success messages, alerts should only fire when something goes wrong. (×1)
- <db> doesn't raise <error code> when revoking a role. a multi-account revoke where only some accounts hold the role succeeds and removes that edge, and revoking from an account that doesn't hold it is silent too. so the old single revoke already handled the partial case. could we drop `revokePerVariant`, `isNoSuchGrantErr` and `splitAccount`? per-variant also means a failure halfway leaves some accounts revoked and others not. (×1)
- I think this shipped in 0.1.1, not 0.1.0. The 0.1.0 tag and image still have the old config fields (the split is a later commit). Same in README lines 27 and 29. (×1)
- not sure it matters, but a 403 from mega-api here (admin not in the admin group) gets retried once by the 403 handler in `axiosInstance.ts`, so the PUT goes out twice. nothing gets written and the toast says "forbidden". those admins still see a working switch though. (×1)
- if the save works but the reload fails, the admin sees the success toast and a `getPersonas` error toast together. the change did save so its just confusing, fine to leave (×1)
- could use one test for a failed save, switch stays put and the error toast shows. these tests also log a bunch of `act(...)` warnings. (×1)
- an error in one region stops the whole run before `save()`, and old rows only get cleaned up after a save. the read path doesn't check `computedAt` either, so if one region keeps failing every row freezes. could we skip the failing region, or treat rows older than a day as missing? (×1)
- when a lot of items have exactly the same value, p25/p50/p75 land on the same number and `<=` sends them all to bucket 1, so the "cheapest 25%" label would be off. probably rare, but worth checking the cutoffs in the log once its on dev? (×1)
- `x = fallback[0]` replaces the whole record, so fields from the list entry get dropped. if the list had <field> but no `meta` and the fallback comes back with `meta` but no <field>, it emits nothing and the job still succeeds. same at `x = byName[0]`. copying just the meta keeps them: `if x.Meta == nil { x.Meta = fallback[0].Meta }` (×1)
- this lets roles through on Grant now, main rejected anything that wasn't a user. can we put the user-only check back (and add it to Revoke too)? role grants still sync fine, so reads don't change. (×1)
- is there a way to turn this back off? i only see the enable route, and nothing removes the <resource> or the `<Tag>` tag. (×1)
- if this gets allowed on a shared box, `<fn>` swaps the owner on claim but looks like it keeps this tag. so whoever claims it would get access without an admin picking them. maybe refuse shared owners here, or drop the tag in `<fn>`? (×1)
- where does `<value>` come from? i cant find it in `<config file>`. (×1)
- this replaces the default config without `<Setting> no`, and the default is yes. so the user can also log in with their password. if its meant to be keys only, worth adding it. <link> (×1)
- the restricted groups all get this profile through their roles, so the tag is the only thing keeping it off there. worth a check here too, as a backup for the one in the api? (×1)
- heads up, `<instance>` has the test group but no `<Tag>` tag, so once this lands this branch would turn it off on it. the other one is tagged so thats fine. (×1)
- a complete history can still fail the sync here. a first result of 200 rows hits the 100/200/250 guess and gets split. if one half comes back with exactly 100 rows on the same instant, its not the first request anymore, so it errors and tells the admin to raise `<config-key>` when nothing was cut. a half smaller than a result we already saw cant be capped, so could we keep the biggest count seen in the window state and skip guesses at or below it? requiring the cap like <reviewer> suggested would fix it too. <link> (×1)
- `<userID>` is the user's login (it's what goes into `<SetLogin>`), and it ends up in 16 error strings and log fields in this file (also <line list>). those land in task errors, could we drop it and name the pass or the item id instead? (×1)

### Top-level PR/MR comments

- tested this locally. `role[]` isn't the cause, the empty `query=` is. `?role[]=admin` alone gives a real meta. add `&query=` and meta goes null. this pr still pulls in `vendor.CommonOptions` which has no omitempty on Query, so `&query=` still goes out on every request and the cursor won't move at >100/role. (×1)
- docs/api.mdx table is stale, doesn't reflect the new create / delete / actions surface. same in readme. worth a pass before merge. (×1)
- that api key in the deleted .claude/settings.json from dc05c3e is still in git history. rotate it before merge. (×1)
- I don't think this is a blocker, and this would add pagination to the delete/update operations, which would have side effects. I think we should keep it as is. (×1)
- closing as won't fix. the owner update already fails cleanly with a 400, not worth a breaking change. moving owner to `base_owner` changes its id and forces a one-time remove+add on every account. (×1)
- @alice @bob done with the feedback, mind taking another look? (×1)
- closing, the bug is in <other-repo>. this repo already does it the right way, and the `<function>` removed here isnt called anywhere. fix is in <link> (×1)
- <api> returns 401, not a 500, for an expired or bogus bearer. (×1)
- <platform> ignores it until the follow-up lands, and the customer was on a different auth mode last time we checked so it wouldn't help them yet. (×1)
- it's opt-in, <feature> has its own permission policy so read-only setups don't grant writes. confirming with product. (×1)
- added the builder tests and turned on the CI sync test against the mock server. (×1)
- fixed the title and description. (×1)
- > `<path>` still doesn't model `<field>` on <records> did it in this PR. the test server has `<field>` on <records> now plus a row that the flag excludes, so a sync with the flag on drops it. (×1)

### New line comments — nit

- expand-columns is a string slice, same as skip-database above. could show comma-separated here: `"mydb.mytable,otherdb.othertable"`. (×1)
- `optionalStringField` at line 501-504 already does `strings.TrimSpace(raw)`, so the outer `strings.TrimSpace(...)` here is redundant. can drop it: `if mapped := optionalStringField(profileMap, "email"); mapped != "" {`. (×1)
- let's not log `user_id`, it's user data. `role` is enough here. and this can be `Debug` instead of `Warn`. (×1)
- needs a prettier pass, this line and the new test. (×1)
- nit: rest of the file uses `SLOW_CALL_TIMEOUT_SECONDS`. mega-api stops after 5s on this one anyway, so a named constant would read better than `30`. (×1)
- nit: the other thunks here use the typed `createAsyncThunk<...>` with `rejectWithValue(toRequestError(...))`. errors still show fine, it just doesn't match the rest of the file. (×1)

### Answers

- This was a misconfiguration on our side. Remote desktop was flagged as disabled on your workstation, so the dashboard stopped offering it. That's fixed. Refresh the dashboard and it should be back in the connect options. (×1)
- hi, good! no, i didn't turn anything on at the account level. it was a dev account from the developer program and the only thing i did was add the reports scope to the API client. with the scope it returned all 22 reports. (×1)
- fixed, it falls back to the normal reader now when the compacted sync is older. (×1)
- yeah, thats from the bump. (×1)
- gone after merging main. (×1)
- done. (×1)

### Replies — clarifying / asking back

- deployment names are unique per cloud account, so no collision risk. also pre-existing, not new in this PR. (×1)
- if a workspace's in both lists, exclude wins. (×1)
- i split it in two. oauth now errors on a failed account check instead of just warning, so it won't silently drop data. for token mode i kept the warn but added what you asked for: a config help-text note that it skips account-level data (use oauth for that), plus the docs warning. (×1)
- the already absent case returns `204`, not a 404, so `RemoveItemFromList` is already idempotent. (×1)
- yeah, this branch is what introduced `autherror.go` (the `name` param for multi-db), and the other pr adds the postgres detection on top. didn't want to duplicate `pg.IsAuthError` here and ship a conflicting change, so whoever lands second rebases `autherror.go` onto the other. final file ends up with both the db-name context and the postgres branch. (×1)
- yeah, still there. low priority like you said. the combo is still rejected, just after a wasted connect and discovery run. (×1)
- the `..._MySQL` full-path create/delete tests are already on the branch, so mysql gets end-to-end coverage too. the extra queries opt in and use `|keyword` now. (×1)
- intentional, not a missed classification. a code-less 404 here cannot be told apart from a routing or directory failure, so we fail loud rather than report a delete that never happened as already-deleted. (×1)
- confirmed: a null or missing `Data` yields an empty set, not an error. (×1)
- audited all seven against the openapi. only `listOrders` uses the container, and only when `limit` is sent. the rest are bare arrays, `Invoices` included. no sibling shares it. (×1)
- outdated, the test expects the partial result now. (×1)
- i removed the line to follow the mental model that we talked about (×2)
- flipped this back, a 404 on delete is success again per the thread on `Delete`. (×1)
- this is the order we just created. `AlreadyExists` comes from the pre-check before `batchInsert` so is not the same (×1)
- on purpose, the user still holds the Basic plan so success would be wrong. hiding it with `ReadOnly` is a follow-up. (×1)
- `Name` is exact (case-insensitive), partial names come back empty. the response has no name to compare, so i updated the doc comment instead. <link> (×1)
- agree. the client can't build `baseUrl` from the region yet, `httpclient.v2` only takes one config field. ok to leave it until a computed `baseUrl` lands in the client? (×1)
- agreed, that's a platform question. reworded the comment so it doesn't assume one job per process, it just says overlapping jobs evict each other and refetch. (×1)
- it merges, the other `UserSettings` stay as they were. (×1)
- apps part is in the dev guide, linked it in the doc. couldn't find the spaces part documented, but the delete fails with `ResourceInUse` while a space is still attached, so the doc just names that error now. (×1)
- kept it in its own commit, added the h2 test. (×1)
- LRU now and failed loads don't take a slot. a third overlapping job can still evict the oldest one. (×1)
- workers can't read the resource profile yet. the follow-up pr adds that, i'll drop the extra describes once it lands. <link> (×1)
- ~200 KB token for a 200 KB <field>. rows are keyed without the <field> now, so old tokens still match too (×1)
- should i make <option> the only step for <setting>? (×1)
- not in the `<Endpoint>` docs, so i checked on a tenant. first window alone matched 26 rows, second alone 4, both 26, so it's an OR. a bad timestamp now gets logged and the row is still reported. (×1)
- not sure yet, asking the customer. docs now say those instances aren't supported. (×1)
- no <vendor> creds in ci for this repo yet. tested it end to end against a test account instead. (×1)
- yes, expected. the docs already say it, in the <feature> paragraph. (×1)
- not on purpose. `List` gets the same handling now, a 403 still fails the page. (×1)
- checked on two <env>s. without the permission, both routes return 403 `<CODE_A>` even for unknown IDs. with it, an unknown ID is 404 `<CODE_B>`. only thing i couldnt test is a record hidden by row-level security inside a permission the account does have. (×1)
- reverted the <change>, back to `<field_a>` -> `<table>`, so it matches the other <modules>. asked the owning team to populate `<field_a>` / `<field_b>` here <link> (×1)
- the fallback has a test now. still no <vendor> creds in ci, so i added fake-<vendor> tests that run list, grants, grant/revoke, create and delete through the real client. (×1)
- decided it in `<function>`: a <parent> 404 re-checks the <item>. both gone stays `NotFound`, <item> still there fails the sync with `Internal`. <link> (×1)
- nothing was failing, the <thing> just wasnt listed. switched to `<Constructor>()`. (×1)
- pushed <sha>. it still goes through `orders` first so it matches the other lookups, then takes the last hop from `payments.source_id` like you suggested: <sql snippet>. change tracking on `payments` is back too. every prod key resolves, no duplicate rows (×1)
- the api takes it and the object stays `<Active>`, so grant now runs `<validateTarget>` and the account check on the target too and returns `InvalidArgument`. (×1)
- not confirmed live yet, we'll ask the customer to run that query before turning it on. flag is off by default. (×1)
- noted, whoever merges second fixes the constructor call in the test helper. (×1)
- yep, the constructor never reads it and the vendored copy is still the old version, so the box does nothing today. going with (b): once the other PR is released i'll bump the vendored copy and pass the bool through here. (a) doesn't fit since the field only shows in-process, and (c) leaves a map entry with nothing behind it. keeping this as a draft until then, and agreed on the hold. not sure yet how the customer runs it, checking (×1)
- <person>'s answer is in this thread: <link>. (×1)

### Ticket status updates

- PR is up: <link>. It's only been tested against a mock <vendor> server, since we don't have a real <vendor> account. Could the customer from the support ticket run a first import with OAuth 2.0 client credentials once this ships? That would be our live check. Existing token setups don't need any changes. (×1)
- Can't test this in staging yet. The tables are deployed and refreshing but empty. Blocked on two things: <vendor> can't create disputes on migrated transactions. `getAllTransHistory` returns 503 for migrated accounts. Migrated adjustments aren't linked to their line, `source_table`/`source_id` are empty. The migration team needs to backfill them. Parsing works on a sample transaction id. (×1)

### Ticket comments

- <vendor>'s docs say not to use the query API for bulk export, and a nightly import is a bulk export: > Use the query API within the defined limits. Don't use it for bulk data import or export, or mass operations that can indirectly trigger many requests. [<vendor> API fundamentals](<link>) (needs a developer login) (×1)

### Ticket closing

- Fixed by <TICKET>, out since v0.1.10. Fields that already load by default, like `user_id` and `title`, now get skipped when they're listed in additional report fields, so the import doesn't fail. CSV reports get the same fix in <TICKET>. (×1)

### Ticket status

- This field was only needed for <feature>, so that's tracked in <TICKET> now. Closed <repo>#<N> and moved on to building <service> in Go. (×1)

### Replies

- gated it behind a checkbox, off by default (×2)
- done. (×2)
- empty `<field>` falls back now (×2)
- gated per <scope>, off by default (×1)

### Confirming a fix

- done, `<method>` is mocked and the domain default is modeled now. (×1)
- done. (×1)

### Reply: change made per reviewer

- switched back to the direct `<table>` join you suggested, no `<other_table>` hop now. (×1)
- went with your chat suggestion (×1)

### Answering a reviewer question with a live result

- doesnt reproduce for <kind> requests. two different <things> on the same <scope>, back to back with older ones still pending, both got an `<id>`. so i took "one at a time" out of the message. no docs bullet, ill put it on the ticket. (×1)

### Agreeing to a follow-up

- agreed, i'll put it on the ticket with the rest of the live results. (×1)

## Anti-patterns — what NOT to post

Calibration set. Each entry is something we drafted, the user rejected, and what should have shipped instead. Read this whenever a draft starts to sprawl.

### Restating the whole fix when "done" is enough

- Original comment from reviewer: `should we fetch tags per order? or what's the way to improve it? i think it is going to list all items for each tag`
- Don't post: `moved the tag emit to order.items with `item_path: "$"` + cross-resource mapping in c29c960, so /items paginates once and the per-order /items/{id} reuses cache from the teams + customTags entries. pattern's from examples/a.yaml:158-170 + b.yaml:62-74.`
- Post instead: `done.`
- Why: reviewer raised a concern, we already discussed the fix in chat with the operator, and the commit is linked on the PR. The reply only needs to close the thread. Saving the long-form rationale for the commit message or the PR description is correct; reposting it as a comment is noise.

### AI-slop vocab (never use these words)

Words that instantly read as machine-written. Banned in comment bodies; say what the code actually does in plain words instead.

- `no-op` / `noop` → say "does nothing now" / "the pop is dead now" / "never runs". Example: don't post `the pop is a no-op now`; post `the pop does nothing now, providerId isn't in the body anymore`.
- Also banned (mirrors the global writing-style rule): `leverage`, `robust`, `seamless(ly)`, `streamline`, `delve`, `harness` (as verb), `utilize`, `intricate`.
- Test: would a tired engineer type this word in slack? `no-op` in casual speech, rarely. If it smells like a status-page word, replace it with the concrete thing the code does.
