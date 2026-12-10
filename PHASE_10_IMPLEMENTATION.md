# Phase 10 — Reliability, data integrity and basic moderation

Implemented **2026-12-10 (Asia/Calcutta)**. Nerul pilot, Android only, ₹0, existing local infrastructure. The user explicitly authorized Phase 10 while physical acceptance from Phases 5.5–9 remains pending. **Phase 10.5 execution, cloud deployment and Phase 12 have not begun. No commit was made.**

## 1. Executive summary

Phase 10 delivers durable report/station submission receipts, PostgreSQL serialization of competing contributions/imports, persistent account-specific photographic retry, trusted administrator authorization/provisioning, explicit station verification, fuel offering management and suggestions, reversible report/photo moderation, audit history and a minimal Flutter review interface.

Final backend verification: **347 passed**, including **192 real PostgreSQL/PostGIS cases**; dedicated genuine-concurrency selection **9 passed**. Flutter verification: **134 passed**, **zero analysis issues**, dependency resolution and Android debug build successful. Existing live development checks: **38 public/auth-rejection groups and 28 OSM groups**. An additional **15 real HTTP authenticated/admin groups** ran against an ephemeral server and isolated test database with synthetic JWTs and an explicitly provisioned/revoked test administrator. No real Supabase account was promoted or used for live administrator acceptance.

Development is at **`20261210_04`**, with original data preserved: **1 user, 8 stations, 9 fuels, 13 offerings, 0 reports/items/images, 4 OSM identities**. New receipt/suggestion/audit tables remain empty in development. Repeated saved OSM import made zero changes. Source completion **100%**; phase completion with outstanding physical acceptance **95%**; overall project estimate **77%** under the established ten workstreams (§41).

## 2. Implemented functionality

- UUID `Idempotency-Key` support on report and community station creation, with atomic successful response receipts and material-payload conflicts.
- Transaction locks for report duplicates and shared station/import/catalog writes; database uniqueness remains authoritative.
- Drift-backed pending photographs copied into application-controlled storage, manual retry/discard, restart recovery, account isolation and safe terminal failure states.
- Existing JWT/local role authorization, explicit local role CLI, bounded administrator review lists and protected private photo review.
- Reversible station trust, offering activation/deactivation, reviewed community fuel suggestions, report/evidence visibility and atomic audit records.
- Central availability-view eligibility before ranking, public history/count/image protection, preserved private histories and submitted totals.
- Existing geographic validation, freshness configuration, dynamic catalog, OSM provenance, auth/session and contribution/navigation behavior retained.

## 3. Architecture and decisions

Reuse FastAPI dependencies, SQLAlchemy async sessions/models, PostgreSQL/PostGIS, existing SQL view, Alembic, Supabase JWT verification, Dio/Riverpod/GoRouter, UUID, Drift and path-provider. No dependency, paid service, worker, distributed lock, queue broker, cloud storage or separate dashboard was introduced. The previous `LocalStorage` contract was only an in-memory foundation; Phase 10 uses the already-installed Drift stack for the first actual local SQL database, without creating a general offline reporting/sync system.

The default PostgreSQL READ COMMITTED isolation and separate statements after lock acquisition ensure authoritative rechecks see the preceding committed transaction. Lock collisions can only cause extra serialization. All locks are transaction-scoped and work across backend processes.

## 4. Files created and modified

New backend files:

- `app/models/reliability.py`, `services/contribution_reliability.py`, `services/moderation.py`, `schemas/moderation.py`, `api/v1/endpoints/moderation.py`.
- `migrations/versions/20261210_04_reliability_moderation.py`.
- `scripts/manage_administrators.py`, `scripts/verify_phase10_migration.py`.
- `tests/test_phase10.py`, `tests/phase10_live_smoke.py`.

New mobile files:

- `lib/core/network/submission_intent.dart`, `lib/core/storage/pending_photo_store.dart`.
- `lib/features/stations/photo_queue_controller.dart`, `fuel_suggestion.dart`.
- `lib/features/profile/pending_uploads_screen.dart`, `lib/features/admin/admin_screen.dart`.
- `test/phase10_reliability_test.dart`, `test/phase10_moderation_test.dart`, `test/helpers/photo_fakes.dart`.

Extended backend: auth dependencies, session rollback, sanitized exception handling, model exports/user/report/image relationships, report/station/image/history endpoints, history schema/service, v1 routing, importer lock integration and test marker selection. Extended mobile: Dio timeout, repository headers, report/Add intent retention, foreground photo shortcut, Profile/history/gallery/Details/router and existing report/Add test doubles/cases. Documentation: this report, `PHASE_10_5_TESTING_PLAN.md`, current context, roadmap and root README.

The starting checkout already contained substantial modified/untracked Phases 6–9 work. It was preserved; the full Git diff is not a Phase 10-only diff. Historical implementation reports, configured `.env`, public mobile defines, schema bootstrap and dependencies were retained.

## 5. Report idempotency

Optional UUID header `Idempotency-Key` on `POST /api/v1/reports/availability`. The primary identity is `(local authenticated user UUID, REPORT, key)`. A transaction advisory lock serializes this identity. A matching successful receipt returns the original 201 response, before duplicate-window checks. Different payload returns 409 with `detail.code=IDEMPOTENCY_CONFLICT`. Another user's key cannot read the original receipt.

Report and item are flushed, the successful response is constructed, and the receipt is inserted before one commit. A failure cannot leave a successful receipt for a rolled-back contribution. Responses lost after commit are recovered by retrying the same key. Receipt content is the **original response snapshot**, not a claim that its availability/trust fields remain current; refreshed public Details/discovery remain authoritative.

## 6. Station creation idempotency

The same optional header on `POST /api/v1/stations`, operation `STATION`, returns the original created station for equivalent replay, including its original contributor identity. Station, supported-fuel associations and receipt commit together. New contributions stay `COMMUNITY`, `COMMUNITY_ADDED`, `is_verified=false`. Replay precedes the geographic duplicate check, so the original station is not treated as a new duplicate.

## 7. Fingerprinting and retention

SHA-256 of compact sorted-key JSON from the **validated Pydantic model**. Defaults and parsed UUIDs/numbers are canonicalized; station strings use the existing trimmed schema. Fuel IDs and confirmed-distinct IDs are order-insensitive sets after existing duplicate-ID validation. Signed numeric zero is normalized. Coordinates, accuracy, state, station identity, name/operator/address and confirmation membership remain material; there is no coordinate rounding or weaker threshold. Ignored legacy report fields do not influence the accepted request. Tokens/headers/raw private GPS payloads are not persisted in receipts; only a hash and the successful response/resource links are stored.

Receipts have **no automatic expiry in this pilot**. Keep them while the associated contribution/account exists; FK cleanup follows explicit database deletion, for which no public delete API exists. There is no retention worker. Older clients without a key remain supported and get concurrency-safe duplicate protection, but cannot recover a lost response through a receipt.

## 8. Report duplicate concurrency protection

After receipt serialization, acquire a deterministic transaction advisory lock for `(user, station, fuel)`, then run the original duplicate query and insert in that transaction. The existing configurable five-minute window, matching availability state and PostGIS `ST_DWithin` distance remain unchanged. Different states/fuels/users remain legitimate. The broader per-fuel lock safely covers spatial overlap without rounding coordinates into unsafe buckets. Active offering rows are share-locked so a concurrent disable serializes with a report write.

## 9. Station duplicate concurrency protection

Community creation and OSM apply share advisory lock **91309** before planning/checking/inserting. Authoritative community duplicate detection runs after acquiring it. Existing ≤30 m strong identity matching and ≤100 m review candidates, normalized name/operator behavior, explicit candidate confirmation and Nerul/GPS validation remain intact. Distinct nearby stations are not silently merged. The importer retains its existing source-identity constraints and conservative planning/table lock.

## 10. Lock ordering and limits

Contribution order: receipt identity → report duplicate scope or shared station write lock → applicable offering/target rows. Offering management and suggestions also take shared station write lock before station/suggestion/offering rows, keeping OSM planning compatible with reviewed fuel changes. Station verification/report/evidence moderation use target row locks. Administrator authorization share-locks the trusted user role; explicit revocation waits for an already-authorized in-flight action and denies later actions.

One pilot-wide station/catalog write lock sacrifices parallel writes for a simple correct low-volume Nerul workflow. Reads and unrelated reports do not take it. A long administrative import can delay station/catalog writes; the app treats a timeout as an uncertain keyed outcome. There is no global lock for all reports, Python lock or multi-service infrastructure.

## 11. Transaction integrity

Report/items/receipt, station/offerings/owner/receipt, suggestion decision/association/audits, and moderation state/actor/time/audit commit atomically. Session dependencies roll back exceptions and close sessions. SQLAlchemy failures return sanitized 500 integrity or 503 service errors without SQL/parameters; meaningful validation, duplicate and authorization responses remain. Fault-injection integration tests fail receipt, image and audit insertion after preceding work and verify rollback.

## 12. Persistent photo retry architecture

After a report ID is recovered, the selected image is copied to app-controlled durable storage and a Drift row is created **before upload**. Success removes the row and local copy; failure retains report success and safe retry metadata. Manual foreground retries reuse the existing one-image-per-report server guarantee. Profile → Pending uploads lists all current-account items; the existing report sheet/map shortcut uses this same queue.

## 13. Local schema

`octane_local.sqlite`, Drift schema version **1**, under application documents via existing `drift_flutter`; photographs under application support `pending_photos/{generated-uuid}.photo`. Explicit custom SQL through Drift avoids unnecessary generated-code churn. Table `pending_photos` contains:

| Column | Purpose |
|---|---|
| `id`, `account_id`, `report_id`, `station_id` | Stable local item, originating Supabase account, saved backend report/station |
| `image_path`, `created_at` | Durable generated path and UTC creation time |
| `last_attempt_at`, `attempt_count` | UTC last attempt and count |
| `state`, `safe_error` | PENDING, UPLOADING, RETRYABLE, REJECTED or MISSING, with safe recovery text |

Unique `(account_id, report_id)` and account index; no access/refresh token or administrator credential. Report ID is sufficient stable upload identity because the existing backend permits one evidence photo per report. UPLOADING from a terminated process is restored as RETRYABLE; foreground in-flight IDs remain gated across account-controller recreation.

## 14. Account isolation and retention

Every local query/mutation is account-scoped. Provider replacement clears visible state on logout/switch, checks identity before dispatch and rejects obsolete async results. An already-dispatched request retains its original verified backend ownership; successful cleanup applies to its originating local item, never a new account's UI. Backend report ownership is authoritative.

Pending files/rows are retained until successful upload, explicit discard, application-data clearing or uninstall. Logout preserves durable data for the original account's later sign-in. A small account-scoped local change stream refreshes a replacement controller if the user returns while an earlier upload is still in flight; completion clears its restored queue and refreshes contributions without exposing another account's state. No background upload, time-based deletion or token persistence. Android app-private storage is used; no extra encryption/database technology was introduced.

## 15. Upload reliability and filesystem compensation

Existing unique nonnull `images.report_id` remains authoritative. Upload first row-locks its parent report, verifies owner and visible parent, then preserves existing image decoding/limits/normalization/EXIF removal. Concurrent equivalent retries return one existing image, not extra metadata/files. A hidden parent rejects new/repeated uploads with 409. Invalid images remain rejected even on retry; no global photo deduplication across reports/users.

Known database failure compensates the newly saved file. An uncertain commit first attempts to prove whether the path is referenced; if it cannot verify during an outage, it retains the file rather than deleting valid evidence. Filesystem/database atomicity is **not** claimed. Process death between save and DB commit can leave an orphan; local image-copy-before-row and discard file-before-row windows can similarly leave an unqueued file or missing-file row. There is no automatic orphan deletion that risks removing referenced evidence. Missing rows/files get safe manual recovery; offline inspection can reconcile crash leftovers later.

## 16. Administrator authorization

All `/admin` routes depend on the existing verified Supabase user dependency plus a fresh trusted database role check for exact `ADMIN`. USER and legacy MODERATOR do not gain privileges from JWT/user metadata or Flutter. Missing/invalid token → 401; authenticated nonadmin/revoked role → 403. No public role-assignment endpoint, first-user promotion or privileged Supabase key was added.

## 17. Administrator provisioning commands

From repository root, trusted local database access only:

```powershell
docker compose exec -T backend python -m scripts.manage_administrators list
docker compose exec -T backend python -m scripts.manage_administrators show --user-id EXISTING_LOCAL_USER_UUID
docker compose exec -T backend python -m scripts.manage_administrators grant --user-id EXPLICITLY_SELECTED_LOCAL_USER_UUID --reason "Authorized station review operator"
docker compose exec -T backend python -m scripts.manage_administrators revoke --user-id EXPLICITLY_SELECTED_LOCAL_USER_UUID --reason "Administrator access no longer needed"
```

Grant requires an existing Supabase-linked local profile. Commands require explicit UUID and meaningful reason, preserve contributions and audit role changes as `LOCAL_CLI`. List shows IDs/email/current role/linkage, never passwords/tokens. **No real account was granted privileges here.** The caller must deliberately choose/authorize a real account before running grant; no account UUID is preselected in this report.

## 18. Station verification workflow

Admin reviews unverified/all station lists, source/provenance, public Details and existing fuels/reports/photos; confirms a reason and verifies or revokes verification. Both station trust fields change together; audit stores administrator/time/previous/new/reason. UUID, creator, OSM identity and contributions remain unchanged. Verification of existence never establishes current stock, and imports/photos/reports never auto-verify a station.

## 19. Fuel offerings

Admin uses the existing dynamic catalog to add a missing association or disable/reactivate one. Duplicate associations conflict, unknown/inactive additions are rejected, and relationships are never physically deleted. A new association has UNKNOWN availability unless a legitimate eligible historical report already exists; no synthetic report/GPS/time is generated. Disabled products disappear from active discovery/details and cannot receive new reports; history/evidence survive. Reactivation exposes any genuinely existing eligible report with its actual age.

## 20. Community fuel suggestions

Authenticated users may suggest an active catalog fuel at an existing in-scope station. Already-active offerings conflict; one globally pending `(station, fuel)` pair prevents unnecessary duplicates. The same contributor can recover their pending suggestion; another user receives a generic pending conflict without identity disclosure. Own status endpoint is private. Admin approval/rejection is row-serialized and atomic with offering/audit changes; a competing second decision gets 409.

Selected policy: **no on-site GPS claim is required for a suggestion**, because it establishes neither stock nor verification and requires explicit administrative review. Station scope/catalog/authentication are validated; stock reports retain their unchanged strict GPS rules. Flutter excludes established and own-pending fuels, explains pending review and never makes a pending fuel reportable.

## 21. Report moderation

VISIBLE/HIDDEN is separate from VERIFIED/POSSIBLE/MISMATCH. Admin hide/restore records actor/time/reason and audit without deleting/reassigning reports/items or rewriting original timestamps/geographic classification. Associated photo IDs in the private review list open the protected administrator viewer. Original owners retain personal records and safe moderation explanations.

## 22. Evidence moderation

Admin hide/restore preserves metadata, ownership, association and file bytes. Public gallery, legacy station/report image lists, report references and public counts enforce both image and parent-report eligibility. Original `/images/{id}` returns 404 when hidden/ineligible. There is no unrestricted static upload mount. Authorized admin image review uses a separate JWT-protected route and private no-store responses. Personal history supplies no public URL for hidden content; it does not grant private byte access to contributors.

## 23. Current availability eligibility

Migration changes the existing `station_current_availability` view to filter visible VERIFIED/POSSIBLE reports **before ranking**, with deterministic report-time/UUID tie order. Hiding the latest report selects the latest remaining eligible report, or UNKNOWN through the existing offered-fuel outer join. Restoration re-enters selection. Discovery/Map/Details reuse that view and the existing configurable freshness expressions. Original report time determines freshness. No second current-selection algorithm was introduced.

## 24. Audit history

`moderation_audit`: UUID, administrator FK (null only for trusted local CLI), source, action, target type/UUID, JSON previous/new state, reason and UTC timestamp. Covers verification/revocation, offering changes, suggestion decisions, report/photo hide/restore and role changes. Audit and change share one transaction; no ordinary API can modify history. Target snapshots contain state/IDs rather than authentication material or precise reporter GPS. Repeated explicit moderation actions may record additional no-op audit entries; clients refresh after an uncertain action rather than automatically replaying it.

## 25. Administrative API contracts

All paths below are under `/api/v1`; every `/admin` route requires ADMIN. Lists use `{items, limit, offset, has_more}`, deterministic timestamp/UUID order, default 20/max 100 and offset 0–100000. Station fuel catalog management is bounded at 100 associations (existing catalog has nine).

| Method/path | Purpose |
|---|---|
| GET `/admin/stations?verified=false` | Unverified review; omit filter for all, source/provenance/creator included privately |
| POST `/admin/stations/{id}/verification/{verify\|unverify}` | Explicit verification decision |
| GET/POST `/admin/stations/{id}/fuels` | Existing active/disabled associations; add catalog fuel |
| PATCH `/admin/stations/{id}/fuels/{fuel_id}` | Activate/deactivate |
| GET `/admin/fuel-suggestions?state=PENDING` | Pending or selected terminal state |
| POST `/admin/fuel-suggestions/{id}/{approve\|reject}` | One terminal decision |
| GET `/admin/reports`, `/admin/evidence` | Recent review, optional station filter; report includes all items/photo IDs |
| POST `/admin/reports/{id}/{hide\|restore}` | Reversible report visibility |
| POST `/admin/evidence/{id}/{hide\|restore}` | Reversible image visibility |
| GET `/admin/evidence/{id}/image` | Authorized normalized bytes, including hidden content |
| GET `/admin/audit` | Private audit history |
| POST `/stations/{id}/fuel-suggestions` | User-only missing-fuel suggestion |
| GET `/stations/{id}/fuel-suggestions/me` | User-only own suggestion states |

Actions require trimmed `reason` length 5–1000, reject extra fields and return `{id, state}`. Fuel POST adds `fuel_type_id`; fuel PATCH adds `active`. Suggestion POST accepts only `fuel_type_id`. Unknown IDs → 404 or catalog-validation 422; duplicate/terminal decision → 409; invalid reason/identifier/pagination → 422. OpenAPI documents exact schemas.

## 26. Flutter administrator interface

Profile entry appears only when the backend profile says ADMIN. Direct review routes also gate on authenticated backend profile; the server remains authoritative. A list selector provides stations, suggestions, reports, evidence and audit; unverified-only switch, bounded load-more, Details/fuel management, protected photo viewer, confirmation/reason form and loading/empty/error/retry states are included. Revoked access handles 403 and invalidates the profile. Mutations refresh discovery/details/histories/statistics and map state. No separate application or unrestricted record editor.

## 27. Network handling

Dio retains 10-second connect/receive limits and adds a 30-second send limit. Forms disable repeat presses, preserve input, retain the exact dispatched GPS/payload and key on ambiguous transport/5xx failure, and change intention after material edits or explicit fresh GPS. No automatic write retry. Duplicate/idempotency conflicts, GPS/unoffered validation, authentication, permission and upload errors have safe recovery messages. Permanent photo 400/403/404/409/413/415/422 becomes REJECTED; missing file becomes MISSING; network/401/5xx remains recoverable after connection/authentication recovery. Stale caller objects cannot bypass persisted terminal status or dispatch a duplicate retry.

## 28. Database migrations

Revision **20261210_04**, following 03: adds report/image moderation columns/checks/FKs; contribution receipts with composite key/resource checks/FKs; fuel suggestions with pending unique partial index/state checks/FKs; private audit table/actor-source constraint/index; replaces the existing availability view definition. Existing values are not rewritten. Historical content starts VISIBLE with null moderation metadata.

Fresh bootstrap + all revisions passed on `octane_phase10_fresh_test`; populated historical clone upgrade/preservation passed on `octane_phase10_upgrade_test`; test DB and backed-up development reached head. Like earlier revisions, downgrade deliberately refuses to discard history; restore the prior backup for rollback. Development backup: ignored `.local/backups/phase10-before.sql`.

## 29. Local persistence migration

Schema version 1 creates `pending_photos` and its index lazily on first real use. The repository had no existing Drift database to upgrade. Existing in-memory-only slots cannot be recovered after an old process terminates; newly queued items are durable. No full offline report queue is migrated or introduced. Future SQL schema changes must increment version and supply a Drift migration.

## 30. Security and privacy

Verified identity/local ADMIN only; no client role elevation, JWT metadata privilege, embedded administrator credentials or real-account promotion. Public schemas omit contributor identity/GPS/storage paths. Private endpoints are account-scoped; administrative lists/images/audits are private. Submitted Profile totals keep counting all submitted reports/stations/successful photos, including hidden ones; private per-report evidence counts also retain submitted-photo meaning. Public counts include eligible visible content only.

Already retrieved/cached public image bytes cannot be recalled. Current byte routes enforce visibility and no-store; client refresh removes hidden metadata/images. Local photographs/queue remain app-private on the device until cleanup/uninstall; authentication secrets are not added to them. Generic database errors avoid SQL/driver leakage.

## 31. Automated results

| Check | Phase 9 | Phase 10 final | Fail / skip / deselect |
|---|---:|---:|---|
| Complete backend suite | 298 | **347 passed** | 0 / 0 / 0 |
| Real PostGIS selection (included above) | 144 | **192 passed** | 0 / 0 / 155 |
| Dedicated concurrency (included above) | Not separately defined | **9 passed** | 0 / 0 / 338 |
| Complete Flutter suite | 98 | **134 passed** | 0 / 0 / 0 |
| Flutter analysis | 0 issues | **0 errors/warnings/info** | None |
| Dependency resolution | Passed | **Passed** | No packages added/upgraded |
| Android debug APK | Passed | **Passed** | Physical install not performed |

49 backend additions: 48 DB-backed cases and one pure fingerprint case. Flutter additions: two station retry widgets, two report retry/button widgets, 17 intent/storage/queue tests and 15 admin/suggestion/pending-interface widgets. Existing tests were preserved; native/file doubles are explicit. Real Drift close/reopen and durable copied-byte tests passed on the host, without claiming Android process-death acceptance.

Initial development checks exposed a changed integrity-error status, missing Flutter test imports, a missing widget-test pump, and formatting/lint command issues. These were corrected, not hidden by weakening expectations. Final counts above supersede intermediate results. One existing Starlette/httpx deprecation warning and Gradle native-access warnings remain nonfatal. Dependency resolution reports 101 newer incompatible versions without upgrading them. Restricted Docker/SDK access was retried with approved access; no unresolved environment blocker remains.

## 32. Real PostgreSQL/PostGIS results

The explicit `postgis` selection passed **192**, **155 deselected**, no failures/skips, on isolated migrated `octane_phase6_test`. It includes actual spatial matching, current-view fallback/freshness, independent transactions, constraints, ownership/role checks, offering/suggestion actions, audit/image/receipt rollback and OSM compatibility. It is a subset of 347, not 192 additional backend tests. Historical clone additionally preserved one real database report/item/image metadata relationship through migration.

## 33. Concurrency results

Nine selected cases passed using genuinely independent SQLAlchemy sessions/connections: report same-key replay, report matching unkeyed duplicate, station same-key replay, station geographic duplicate (eight competing requests each), held-lock blocking/release with distinct PostgreSQL PIDs, competing suggestion approval, competing rejection (four each), six concurrent evidence retries yielding one 201/five 200 and one file/record, and OSM/community competition. Duplicate unkeyed races produce one 201/seven 409; same-key races produce eight successful responses for one UUID. No in-process mocked lock is used to prove this.

## 34. Regression commands

From `D:\octane` (outputs also retained in ignored `.local/phase10-*.log` where recorded):

```powershell
docker compose ps
docker compose config -q
docker compose exec -T db pg_dump -U postgres -d octane | Set-Content -LiteralPath '.local/backups/phase10-before.sql' -Encoding utf8
docker compose exec -T backend python -m scripts.verify_osm_import --save data/osm/before-phase10.json
docker compose exec -T backend env DATABASE_URL=postgresql+asyncpg://postgres:postgres@db:5432/octane_phase6_test alembic upgrade head
docker compose exec -T db createdb -U postgres -T octane_phase9_upgrade_test octane_phase10_upgrade_test
docker compose exec -T backend env DATABASE_URL=postgresql+asyncpg://postgres:postgres@db:5432/octane_phase10_upgrade_test python -m scripts.verify_phase10_migration --save data/osm/phase10-historical-before.json
docker compose exec -T backend env DATABASE_URL=postgresql+asyncpg://postgres:postgres@db:5432/octane_phase10_upgrade_test alembic upgrade head
docker compose exec -T backend env DATABASE_URL=postgresql+asyncpg://postgres:postgres@db:5432/octane_phase10_upgrade_test python -m scripts.verify_phase10_migration --compare data/osm/phase10-historical-before.json
docker compose exec -T db createdb -U postgres octane_phase10_fresh_test
Get-Content -LiteralPath 'backend/init-scripts/01-init-postgis.sql' -Raw | docker compose exec -T db psql -v ON_ERROR_STOP=1 -U postgres -d octane_phase10_fresh_test
Get-Content -LiteralPath 'backend/init-scripts/02-seed-data.sql' -Raw | docker compose exec -T db psql -v ON_ERROR_STOP=1 -U postgres -d octane_phase10_fresh_test
docker compose exec -T backend env DATABASE_URL=postgresql+asyncpg://postgres:postgres@db:5432/octane_phase10_fresh_test alembic upgrade head
docker compose exec -T backend env DATABASE_URL=postgresql+asyncpg://postgres:postgres@db:5432/octane_phase10_fresh_test alembic current
docker compose exec -T backend alembic upgrade head
docker compose exec -T backend alembic current
docker compose exec -T backend env TEST_DATABASE_URL=postgresql+asyncpg://postgres:postgres@db:5432/octane_phase6_test pytest -q -p no:cacheprovider --tb=short
docker compose exec -T backend env TEST_DATABASE_URL=postgresql+asyncpg://postgres:postgres@db:5432/octane_phase6_test pytest -q -p no:cacheprovider --tb=short -m postgis
docker compose exec -T backend env TEST_DATABASE_URL=postgresql+asyncpg://postgres:postgres@db:5432/octane_phase6_test pytest -q -p no:cacheprovider --tb=short -m concurrency
docker compose exec -T backend env TEST_DATABASE_URL=postgresql+asyncpg://postgres:postgres@db:5432/octane_phase6_test python -m tests.phase10_live_smoke
docker compose exec -T backend python -m tests.phase8_live_smoke
docker compose exec -T backend python -m tests.phase9_live_smoke
docker compose exec -T backend python -m scripts.import_osm_stations --input data/osm/nerul-2026-12-10.json --dry-run --report-prefix data/osm/phase10-osm-dry-run
docker compose exec -T backend python -m scripts.import_osm_stations --input data/osm/nerul-2026-12-10.json --apply --expect-database octane --report-prefix data/osm/phase10-osm-repeat
docker compose exec -T backend python -m scripts.verify_phase10_migration --compare data/osm/before-phase10.json --save data/osm/phase10-final-preservation.json
docker compose exec -T backend python -m compileall -q app scripts tests migrations
git -c safe.directory=D:/octane diff --check
```

Focused development commands used the same pytest flags with `tests/test_phase10.py` (final 49 passed), and `tests/test_auth.py tests/test_image_endpoints.py tests/test_station_contributions.py` (89 passed). Git uses a per-command ownership exception, without changing global Git configuration.

From `mobile`:

```powershell
flutter pub get
flutter analyze --no-pub
flutter test --no-pub --reporter expanded
flutter test --no-pub --reporter expanded test/phase10_reliability_test.dart
flutter test --no-pub --reporter expanded test/phase10_moderation_test.dart
flutter test --no-pub --reporter expanded test/add_station_test.dart test/report_availability_sheet_test.dart test/phase10_reliability_test.dart
flutter build apk --debug --no-pub --dart-define-from-file=../.local/mobile-defines.json
```

`dart format` ran on touched/new Dart files; `dart fix --apply --code=curly_braces_in_flow_control_structures lib` and the corresponding `test` command applied only brace lints. No dependency upgrade or test removal.

## 35. Android build

Debug APK compilation passed (`assembleDebug` **26.5 s**) using the existing ignored public mobile defines. Artifact: `mobile/build/app/outputs/flutter-apk/app-debug.apk`, **228,604,486 bytes**, SHA-256 **`41FA032947DB804F3D5339D92CD043B3C67048CAE31EB58C5572BA263CF3DF00`**. It was **not installed or physically exercised** in this phase. This is a local debug build, not a signed final standalone release or deployed-server acceptance.

## 36. Live API smoke results

- Existing running development backend: **38** read-only public/auth-rejection check groups passed; **28** import-specific read-only groups passed. Groups overlap and are not unique endpoint counts.
- Isolated ephemeral real HTTP server: **15** authenticated/admin groups passed with verified synthetic HS256 test JWTs, real test DB profiles, explicit trusted CLI grant/revoke, actual reports/images/suggestions, moderated public/private retrieval and audit. Child server stopped; fixture DB records/files cleaned up. No test fixtures were written to development.
- Real Supabase sign-in/token-refresh/callback or a real account's live administrator acceptance was **NOT RUN**. No real privilege provisioning is claimed. The isolated test server used separate auth environment overrides only for its subprocess, never the configured development `.env`.

## 37. Data preservation

Pre-migration backup and original row hashes were recorded before edits. Fresh, populated clone and development migration passed. `verify_phase10_migration` compares all original columns/rows (excluding only four additive moderation columns on reports/images); source identities and all other old values must match exactly. Development retains 1/8/9/13/0/0/0/4 user/station/fuel/offering/report/item/image/source counts and zero new administrative/receipt rows. Historical clone retains 1 user/4 stations/9 fuels/12 offerings/1 report/1 item/1 image. Migration adds neutral visibility defaults and intentionally changes the view; it does not claim an unchanged view hash. OSM dry run/repeat: four unchanged, zero inserts/updates/new associations and no new retrieval. No seed deletion, station merging, fabricated offerings, evidence or trust changes.

## 38. Limitations and scope decisions

An app terminated **before a report/station identifier is recovered** loses its in-memory intended request/key; a reopened form is a new intention. No full durable offline report queue was requested. A process killed between receiving the report ID and finishing durable photo copy/queue insertion also has a documented recovery gap. Filesystem/SQL crash windows, prior public caches, approximate Nerul boundary, uncertain OSM locations/offerings and legacy seed identity remain explicit limitations.

Durable host tests are not Android hardware/process-death proof. No background uploading, automatic station verification, destructive moderation, unrestricted editing, machine-learning system, paid service, iOS, deployment or later-phase execution was added. The local retention policy is manual/indefinite. Request fingerprints use exact parsed location/accuracy; deliberate fresh GPS materially changes a contribution intention. Administrators inspect facts manually; suggestions do not assert on-site presence. No scope deviation beyond adapting endpoint names and reusing the existing upload uniqueness guarantee was necessary.

## 39. Physical-device acceptance

**Pending, not passed:** actual permissions/location services, ≤35 m GPS at real stations, camera/gallery/EXIF flow, restart with pending photo, upload interruption/lost response, app termination, account switching, actual SDK token refresh/email callback, MapLibre/native navigation and administrator operation on Android. Also pending: imported station existence/center/name/brand/real fuel facts and unresolved seeds. Historical user observations remain historical. See the preserved `NERUL_PHYSICAL_ACCEPTANCE_CHECKLIST.md` and the prepared Phase 10.5 plan for consolidated execution.

## 40. Phase 10 completion

Scoped source **100%**. Automated regression, real database, defined concurrency, trusted test-only provisioning/authorization and host durable-retry checks passed. **Phase estimate 95%**, reserving 5% for device/field acceptance, following the prior phase methodology. Real Android/review-operator acceptance is pending. Test-count increases are evidence, not the completion formula. Phase 10.5's extensive acceptance exercise is not credited or executed.

## 41. Overall completion methodology

Ten equally weighted workstreams from Phase 9:

| Workstream | Phase 9 | Phase 10 | Justification |
|---|---:|---:|---|
| Android client foundation | 0.80 | 0.80 | No new physical foundation acceptance |
| Nerul mapping/discovery | 0.95 | 0.95 | Existing functionality preserved; field facts remain |
| Zero-cost local setup | 0.95 | 0.95 | Still local; no deployment credit |
| Authentication/profile | 0.85 | **0.90** | Trusted backend administrator authorization, explicit audited provisioning/revocation and protected review workflows added; live SDK/device acceptance remains |
| Availability reporting | 0.65 | **0.80** | Recoverable keyed submission, transaction duplicate protection and reversible moderation/current-state eligibility delivered; real on-site and consolidated reliability acceptance remains |
| Community station mapping | 0.95 | 0.95 | Idempotency/locking strengthens existing capability without awarding unperformed field verification |
| Geospatial verification | 0.75 | 0.75 | Exact existing rules preserved; no new physical GPS evidence |
| Photographic evidence | 0.65 | **0.80** | Durable multiple-account local retry, controlled cleanup and moderated public access delivered; Android capture/restart acceptance remains |
| Basic moderation | 0.00 | **0.80** | Working authorization, CLI, station/fuel/suggestion/report/photo actions, audit and Flutter review with real DB/concurrency/isolated HTTP verification; real operator/device acceptance and consolidated stabilization remain |
| Free cloud deployment | 0.00 | 0.00 | Not begun |
| **Total** | **6.55/10 = 65.5% → 66%** | **7.70/10 = 77%** | Capability changes only; no credit for Phase 10.5, physical work or deployment not performed |

## 42. Phase 10.5 readiness and stopping point

**Phase 10.5 can begin when authorized.** No unresolved implementation/environment blocker is known. Its mandatory consolidated plan has 95 cases, every one NOT RUN, covering all Phases 1–10, real database/concurrency, auth/privacy/moderation, Flutter/native Android/Nerul workflows, failure recovery and the 16-step end-to-end journey. Deployment requires review of that checkpoint's acceptance criteria. This task stops after Phase 10 implementation/regression/documentation/plan preparation; no Phase 10.5 execution, cloud deployment or commit.
