# Octane — Current student-project progress and roadmap

Updated **2026-12-10 (Asia/Calcutta)** during Phase 5.5. This section supersedes the production-release assumptions, estimates, old scope questions and proposed roadmap in the historical audit retained below.

## Revised objective and completion assessment

Deliver an **Android student demonstration** of crowdsourced fuel availability/geospatial station mapping in **Nerul, Navi Mumbai, Maharashtra, India**, within **nine days**. Preserve the stack and local PostgreSQL/PostGIS; Supabase provides Auth only. Development and Phase 5.5 testing are local; the revised overall project scope includes a free cloud deployment. Guests browse public information, contributions require login, and future community additions remain unverified until review.

The map, station sheet, GPS reporting, fuel status/freshness and sanitized photo/retry slice existed before Phase 5 and remain in source. Phase 5 adds accounts, sessions, profiles, verified local identities and contribution ownership. The student demonstration is still incomplete: station creation/catalog/duplicates, useful Nearby search/filters, enhanced details/history, Nerul OSM import, durable retry/basic moderation and the final tested APK remain. Historical commercial-production percentages are not the measure for this scope; no runtime-completion percentage is inferred from mocked tests.

## Phase 5 outcome and checks

Implemented Supabase email/password registration/login/logout, confirmation-required handling and Android callback, SDK persistence/refresh integration, protected Dio requests, guest browsing, basic Profile/name editing, FastAPI signature/expiry/issuer/audience validation, automatic default-USER local profiles and report-owner-only image uploads. Removed the shared reporter without reassigning historical contributions.

Migration `20261210_01` adds a unique Supabase mapping and removes only the mock Auth foreign key while preserving data. Phase 5.5 applied it to the backed-up development database, a fresh test database and a restored historical clone; original identities and contribution relationships were preserved. **76 backend tests pass without skips**, including **16 real PostgreSQL/PostGIS cases**. Full Flutter analysis is clean and **16 Flutter tests pass**. The user reports successful live Supabase login/profile creation and Wi-Fi health on the Android phone. Session restore, token refresh and reporting near the Nerul seed stations remain pending. See [PHASE_5_5_TESTING_REPORT.md](PHASE_5_5_TESTING_REPORT.md) for the latest build/device status.

Stabilization fixed the stale `MyApp` test, missing Android foreground permissions, unbounded map GPS wait, misleading health readiness and a stale mock-Auth integration fixture. Compose loads root settings and no longer emits the obsolete-version warning. Photo ownership/retry rejection and concurrent profile creation have real-database coverage. Report duplicate-check races and write idempotency are documented and deferred to Phase 10.

## Approved development sequence

| Phase | Deliverable | Acceptance focus | Status |
|---|---|---|---|
| **5** | Authentication and user management | Accounts/sessions, profiles, guests and owned contributions | Source complete; runtime acceptance pending |
| **5.5** | Testing and stabilization of Phases 1–5 | Full baseline, migration, real accounts, Android core flow and blocking fixes | **In progress; live/device acceptance pending** |
| **6** | Community fuel station mapping, fuel catalog and duplicate detection | Authenticated creation, offered fuels, duplicate feedback, unverified until reviewed | Not started |
| **7** | Nearby station discovery, search and filters | Useful Nearby list and fuel/status/distance discovery | Not started |
| **8** | Enhanced station details and contribution history | Station context and current user's contributions | Not started |
| **9** | OpenStreetMap fuel station data import restricted to Nerul | Bounded geography, attribution and duplicates | Not started |
| **10** | Report reliability, persistent photo retry and basic moderation | Restart-safe retry and simple review | Not started |
| **11** | Final UI refinement, integration testing and Android APK build | Final demo acceptance and installable Android artifact | Not started |

## Nine-day allocation and stopping point

Suggested scope timeboxes: day 1 Phase 5; day 2 Phase 5.5; day 3 Phase 6; day 4 Phase 7; day 5 Phase 8; day 6 Phase 9; day 7 Phase 10; days 8–9 Phase 11. These are not a delivery guarantee. Configure Supabase before stabilization. iOS, advanced moderation, extensive offline sync and commercial/cloud operations are outside the required demonstration.

At the time this roadmap snapshot was authored, no commit had been made. Phase 6 remains on hold until the user approves the testing results. The current weighted completion estimates are recorded in `PHASE_5_5_PROGRESS_AUDIT.md`; they are scope-based and are not inferred from test counts.

---

# Historical pre-Phase-5 audit — preserved verbatim for provenance

The following describes the earlier checkout. Its roadmap, production estimates and recommended order are superseded above.

# Octane Project Progress Audit and Roadmap

**Audit date:** 2026-12-10
**Repository:** D:/octane
**Branch:** main at the historical audit snapshot
**Audit scope:** Readme and handoff, backend and mobile source, schema/bootstrap SQL, migrations, tests, Docker and Android configuration, Git history and working-tree changes.

## Executive summary

Octane has a credible **development prototype slice**: the backend can find nearby stations with PostGIS, accept a GPS-checked availability report, derive current availability, and attach a validated photo. The Flutter map, station detail sheet, report form, evidence gallery, and photo-only retry are implemented in source. These features fit the core fuel discovery and community reporting objective.

The app is not yet an MVP or a verified runnable build. The Nearby, Add, and Profile routes are placeholders; station creation, accounts, moderator workflows, and durable offline storage are missing. The documented iOS target has no iOS project in this checkout. I could not execute the test suites or run Docker services in this environment. In addition, the default Flutter widget test still builds a nonexistent MyApp and expects a counter, while the real app root is OctaneApp. That is a likely test compile failure.

**Recommended immediate implementation task:** repair the stale Flutter widget test and establish a green local baseline: Flutter analyze/test and Android debug build, backend pytest against a disposable PostGIS database, then the documented physical-device smoke test. Do this before adding another feature. No application source was changed during this audit. The only new file is this requested report.

The repository does not contain implementation_plan.md. README.md defines Phase 1 and documents Phase 4 photo evidence, but does not define Phases 2 or 3. Therefore, this report cannot truthfully verify every original phase; the roadmap below is a proposed sequence, not a reconstruction of a missing plan.

## 1. Audit method and verification limits

### Checks performed

- Inspected README.md, PROJECT_CONTEXT.md, all backend Python modules, mobile Dart source, backend tests, Flutter tests, init SQL, seed SQL, migration files, Docker Compose, Android Gradle/manifest files, environment template, and dependency manifests.
- Checked Git branch, recent history, working-tree changes, and whitespace errors.
- Ran docker compose config -q: passed. Docker Compose emitted a warning that the top-level version field is obsolete and ignored.
- Ran git diff --check: passed for the tracked change.
- Checked test/runtime availability without installing packages or changing configuration.

### Checks that could not be run

- Backend pytest could not start: the available interpreter is Python 3.14.8 and pytest is not installed (python -m pytest --version reports No module named pytest). No package was installed, per the audit instruction.
- Flutter tests/build were not run. flutter --version produced no output and was interrupted; mobile/.dart_tool/package_config.json is absent, so running Flutter tests would require package resolution first. The source test mismatch below is a static finding, not an executed failure.
- Docker services and PostGIS-backed integration tests could not run: Docker Compose configuration validation works, but the Docker Desktop engine pipe returns permission denied. Tests that require PostGIS also need a disposable TEST_DATABASE_URL.
- The physical Android smoke test was not performed; no device session was available in this audit.
- No production deployment, external Supabase, object-storage, or iOS environment is configured in the checkout.

These limits mean implemented source behavior is verified by inspection, not by runtime execution.

## 2. Current project status

### Implemented in source

- PostgreSQL/PostGIS schema bootstrap, GIST geography indexes, availability view, fuel catalog and four Nerul sample stations: [01-init-postgis.sql](backend/init-scripts/01-init-postgis.sql#L8), [02-seed-data.sql](backend/init-scripts/02-seed-data.sql#L7).
- Nearby station endpoint using geography-based ST_DWithin and ST_Distance, plus fuel status/freshness assembly: [stations.py](backend/app/api/v1/endpoints/stations.py#L29).
- Availability report request validation, station/fuel offering check, GPS accuracy cap, configurable geographic verification, shared development reporter, current-state response, and recent duplicate guard: [reports.py](backend/app/api/v1/endpoints/reports.py#L30), [config.py](backend/app/core/config.py#L87).
- Image upload, size limits, content decoding, image normalization/metadata removal, filesystem storage behind an interface, evidence metadata routes, and retrieval: [images.py](backend/app/api/v1/endpoints/images.py#L32), [image_processing.py](backend/app/services/image_processing.py#L20), [image_storage.py](backend/app/services/image_storage.py#L13).
- Flutter map, station details, availability display, report form, camera/gallery selection, client image checks, evidence gallery, and photo retry: [map_screen.dart](mobile/lib/features/map/map_screen.dart#L20), [report_availability_sheet.dart](mobile/lib/features/stations/report_availability_sheet.dart#L92).
- Basic automated test cases exist: 28 backend test functions across six test files and five Flutter test cases across two files. Several backend tests are explicitly conditional on TEST_DATABASE_URL.

### Partially implemented

- **Mobile navigation:** the map is the only functional tab. Nearby, Add, and Profile render PlaceholderScreen: [app_router.dart](mobile/lib/routing/app_router.dart#L11).
- **Station details:** currently assembled from nearby-search data; there is no dedicated station detail/history API.
- **Availability reports:** one fuel type is submitted per request. The form is tied to a selected station and requires a suitable current GPS fix.
- **Photo retry:** it works within the active form and can surface on station details, but pending image state is a single in-memory Riverpod value: [pending_evidence_upload.dart](mobile/lib/features/stations/pending_evidence_upload.dart#L4).
- **Local persistence:** a LocalStorage interface exists, but only an in-memory implementation is present and it is not wired into report delivery: [local_storage.dart](mobile/lib/core/storage/local_storage.dart#L12).
- **Health checks:** probes exist, but the database-check response still reports status healthy when its database query fails.
- **Database evolution:** bootstrap SQL defines the full schema; the only Alembic revision adds the one-image-per-report index.

### Not started or not evidenced

- Authentication, session handling, profile APIs/UI, and real per-user ownership. Reports use one fixed development reporter: [reports.py](backend/app/api/v1/endpoints/reports.py#L30).
- Station creation/editing, duplicate-station check, station moderation, or offered-fuel editing.
- Fuel catalog endpoint. Fuel type rows are seeded and returned with nearby stations, but there is no GET /fuel-types route.
- Functional Nearby, Add, and Profile screens; station detail/history and report detail endpoints.
- Drift/SQLite schema, durable report/photo queue, background sync, and conflict policy.
- iOS project/build setup, CI, staging/production deployment, production storage, and operational monitoring.

## 3. Progress assessment

Percentages estimate delivered capability against the documented product intent, not source lines. A feature counts as implemented when its code path exists; unexecuted code receives no runtime-quality credit. The original MVP has no formal definition in the repository, so overall estimates use the assumptions described below.

| Component | Completion Percentage | Current Status | Remaining Work | Priority |
|---|---:|---|---|---|
| Backend and API | 55% | Health, nearby search, availability reporting, and evidence routes exist | Auth/profile, station/catalog CRUD, details/history, moderation, pagination/abuse controls; execute tests | High |
| Database and PostGIS integration | 65% | Geography schema, seed data, spatial indexes, and current-availability view exist | Run against disposable PostGIS, manage all schema changes through migrations, plan operational backup/restore | High |
| Flutter frontend | 40% | Map, station sheet, report and evidence UI exist | Three placeholder tabs, auth, add-station, nearby list/filter, profile/history, persistence, verified build | High |
| Map integration and station discovery | 60% | MapLibre, location, nearby markers, details, refresh and attribution are coded | Runtime/device validation, list/filter experience, empty/error-state acceptance, operational tile strategy | High |
| GPS and geographic verification | 70% | Server-side geography distance, configurable thresholds, accuracy cap, and client location handling exist | Real-device accuracy/edge tests, API test execution, clearer verification feedback and telemetry | High |
| Fuel availability reporting | 65% | Single fuel/status report path, station-offering validation, freshness view and duplicate guard exist | Authentication, idempotency, atomic duplicate control, persistent retry and product UX | High |
| Geotagged image uploads and verification | 70% | JPEG/PNG/WebP decoding, EXIF stripping, report-derived coordinates, size/pixel caps, local storage and retry exist | Secure user access, durable retry, production storage/retention, device and PostGIS run | High |
| Authentication and user management | 5% | Role/profile schema and placeholder settings only; API uses a shared development identity | Real login/session, token validation, profile sync, authorization and contribution ownership | Critical before public use |
| Data reliability and report validation | 40% | Geographic checks, freshness calculation, duplicate check and image validation exist | Idempotency, concurrent duplicate handling, moderation, durable offline queue, data provenance and abuse controls | High |
| Testing and quality assurance | 25% | Backend/API and report/photo unit tests exist | Flutter widget test repair, run all tests, PostGIS integration, analysis/build, Android smoke, iOS coverage and CI | Critical for release |
| Security | 15% | Image content is decoded/re-encoded; paths use generated keys; basic upload limits exist | AuthN/AuthZ, privacy controls, rate limits, secure secrets, private evidence access, threat review and retention policy | Critical before public use |
| Deployment and production readiness | 15% | Development Compose stack and container image exist | Production infrastructure, HTTPS, secrets, release signing/IDs, iOS, CI/CD, monitoring, backups, scaling and recovery drills | Critical for production |

### Overall estimates

- **Functional prototype: 55%.** The key map → station → report → photo flow is represented in code, but the build, backend, and device behavior were not executable in this audit; navigation and persistence remain incomplete.
- **MVP: 30%.** A single-station report slice is present, but the intended community product still lacks accounts, station contribution, functional primary tabs, and a verified end-to-end baseline.
- **Production-ready application: 15%.** Compose and local development storage are not a production deployment. Identity, access controls, operating procedures, release setup, and platform validation are mostly absent.

## 4. Verification of documented phases

| Documented phase | Objectives found in repository | Deliverables verified by inspection | Gaps and test status | Assessment |
|---|---|---|---|---|
| Phase 1 — README.md | Repository foundation, Compose/PostGIS, schema/seeds, models, health probes, Flutter foundation | Files and corresponding structures exist, including init SQL, models, API startup, Flutter bootstrap and navigation shell | Docker engine unavailable; backend tests and Flutter build did not run; health DB probe can return healthy after DB failure; mobile tabs remain placeholders | Foundation is present, but “complete” is not runtime-verified |
| Phases 2 and 3 | No objectives or phase definitions found in README.md or this checkout | The current nearby/reporting code exists in the imported project | implementation_plan.md is absent, so original deliverables and acceptance criteria cannot be reconstructed | Not assessable |
| Phase 4 — Report photo evidence | Optional photo on report, upload/list/retrieve, evidence metadata and retry; documented in README.md | Corresponding endpoints, client picker/validator, storage adapter, migration, and unit/widget test cases exist | Tests and physical smoke test could not run; pending retry is in-memory; routes are unauthenticated and storage is local | Implemented as a development feature; not proven complete for release |

The stated technology architecture includes Supabase Auth and Storage in [README.md](README.md#L9). In the code, these remain placeholders; local mock auth rows and filesystem storage are used. This is a documentation-to-runtime distinction, not evidence that Supabase is partially operational.

## 5. Technical debt and risks

| Priority | Finding and evidence | Impact | Recommended response |
|---|---|---|---|
| Critical before public release | No authentication middleware protects write routes; all reports use the fixed development reporter. Evidence list and image retrieval routes have no user authorization, and image bytes are served with public 24-hour caching: [reports.py](backend/app/api/v1/endpoints/reports.py#L30), [images.py](backend/app/api/v1/endpoints/images.py#L217), [images.py](backend/app/api/v1/endpoints/images.py#L243) | Anyone who can reach the service can submit unowned reports; evidence links are public and may be cached. The fixed-reporter check does not provide real ownership. | Implement real identity and ownership checks, decide evidence visibility/retention, and remove public cache semantics for private evidence before external beta. |
| High | Default Flutter widget test still calls MyApp and asserts a counter, while the app root is OctaneApp: [widget_test.dart](mobile/test/widget_test.dart#L14), [app.dart](mobile/lib/app.dart#L6) | The Flutter test target is likely not compilable and does not exercise the current app. CI would expose this immediately. | Replace the template test with OctaneApp startup/navigation tests and run flutter test/analyze. |
| High | Core user journeys are missing: station creation, fuel catalog, auth/profile, and functional Nearby/Add/Profile tabs: [app_router.dart](mobile/lib/routing/app_router.dart#L24), [api_endpoints.dart](mobile/lib/core/network/api_endpoints.dart#L1) | The main community contribution loop is incomplete; route constants can look implemented while corresponding API routes are absent. | Build endpoints and screens against explicit contracts; delete or document unused route constants until implemented. |
| High | A failed photo retry is held as one in-memory XFile/provider value: [pending_evidence_upload.dart](mobile/lib/features/stations/pending_evidence_upload.dart#L17) | Process termination, app restart, or a second failed upload can lose the only retry reference after the availability report was saved. | Persist upload job metadata and file references; define retry, expiry and cleanup behavior. |
| High | No moderation, rate limiting, per-user contribution attribution, or spam/abuse controls are present | GPS validation does not prove a report is truthful; the open endpoint can be abused and status can be manipulated. | Introduce identity-based throttles, moderation/report review rules, auditability and abuse monitoring as part of beta scope. |
| Medium | The recent-duplicate guard is a check followed by insert, without a matching unique constraint or transaction lock: [reports.py](backend/app/api/v1/endpoints/reports.py#L108), [01-init-postgis.sql](backend/init-scripts/01-init-postgis.sql#L79) | Concurrent equivalent submissions can both pass the guard. A report response lost after commit can also leave the client unable to safely distinguish “saved” from “not saved.” | Add an idempotency key for report creation and enforce the intended duplicate rule transactionally or with a suitable database design. |
| Medium | The API health endpoint catches a failed PostGIS query, sets database_connected/postgis_available false, but still returns status healthy: [health.py](backend/app/api/v1/endpoints/health.py#L15) | Readiness probes can report healthy while nearby/report routes cannot access the database. | Return a degraded/unhealthy status or separate liveness and readiness endpoints with correct HTTP status. |
| Medium | Full schema is defined in init SQL while Alembic history contains only the evidence index: [env.py](backend/migrations/env.py#L21), [20260927_01_image_report_unique.py](backend/migrations/versions/20260927_01_image_report_unique.py#L1) | Fresh databases and evolved databases can drift; later model/schema changes have no complete migration history. | Establish a baseline revision and use Alembic migrations for all future schema changes; test fresh install and upgrade paths. |
| Medium | Backend dependency sources differ: requirements.txt includes python-multipart and pytest tooling, while pyproject.toml declares a smaller runtime set and no test extra: [requirements.txt](backend/requirements.txt#L13), [pyproject.toml](backend/pyproject.toml#L12) | Installing via one manifest may not reproduce the Docker/README environment; multipart routes and test tooling depend on packages not declared consistently. | Make one dependency source authoritative, add optional test dependencies, and verify clean installs in CI. |
| Medium | README physical-test guidance says the Android manifest does not opt into cleartext, while the current uncommitted debug manifest sets usesCleartextTraffic=true: [README.md](README.md#L138), [debug manifest](mobile/android/app/src/debug/AndroidManifest.xml#L9) | Instructions are stale and the working tree contains an uncommitted environment-specific change. It is debug-only, but should not be mistaken for release network policy. | Confirm the intended LAN test policy, update README, and retain the override only in the debug variant if still needed. |
| Medium | Compose uses default postgres/postgres credentials and local filesystem evidence storage: [docker-compose.yml](docker-compose.yml#L10), [images.py](backend/app/api/v1/endpoints/images.py#L28) | Safe only as local development defaults; copying the Compose configuration into a hosted environment would expose weak credentials and non-durable local files. | Keep development and production configuration separate; use managed secrets, private object storage, quotas and lifecycle controls. |
| Medium | Report and image size limits exist, but there is no visible rate limiting, request quota, storage quota, or retention cleanup | Repeated uploads/reports can consume CPU, memory and disk; normalized files remain in the named volume without lifecycle policy. | Add per-user/request controls, proxy body limits, storage monitoring, retention/deletion and moderation workflows. |
| Low | Docker Compose warns that its top-level version field is obsolete | Harmless today, but creates avoidable config noise. | Remove the field when touching Compose configuration. |

No clear evidence requires a wholesale architecture rewrite. The PostGIS geography model, append-only reports/current-state view, and replaceable image storage interface are reasonable foundations for the documented scope.

## 6. Proposed roadmap to completion

The phases below are newly proposed because the original implementation plan is missing. Effort is estimated in engineer-days for one experienced engineer, excluding major product-decision delays, external account approvals, and data acquisition.

### Roadmap 0 — Establish a verified baseline

**Objective:** Prove the existing core slice builds and behaves before feature work.

**Tasks:**
- Align the Flutter test with the real OctaneApp root; replace the counter-template assertion.
- Establish local Python/Flutter versions and install dependencies only in a normal implementation session; no dependency installation was performed during this audit.
- Run backend tests. Provision a disposable PostGIS test database from the init and seed SQL and set TEST_DATABASE_URL for integration cases.
- Run Flutter test and analyze, then build/install a debug Android APK with the intended API base URL.
- Execute the Redmi physical-device smoke test: map/attribution/markers/location, report, camera and gallery, evidence reload, denied camera, oversized/invalid file, and interrupted image upload retry.
- Reconcile the cleartext README sentence with the debug manifest working-tree change.

**Likely files:** mobile/test/widget_test.dart, mobile/test/report_availability_sheet_test.dart, backend/tests, README.md, mobile/android/app/src/debug/AndroidManifest.xml.

**Prerequisites:** Flutter/Android tooling, Python test dependencies, Docker Desktop engine access, device and network access.

**Deliverables and acceptance:** Flutter analyze/test passes; backend unit and PostGIS integration tests pass; debug APK builds; device smoke checklist passes or failures are logged with reproducible steps; docs accurately describe debug HTTP behavior.

**Testing:** Flutter tests/analyze/build, backend pytest against PostGIS, manual physical device.

**Effort / priority:** 2–4 days / P0.

### Roadmap 1 — Add identity and protect contribution APIs

**Objective:** Replace the shared development user with attributable accounts and enforce ownership.

**Tasks:**
- Confirm provider. Supabase Auth is the documented default; add actual URL/JWT configuration and token validation rather than placeholder secrets.
- Add mobile sign-in/session handling and secure token storage.
- Add profile synchronization and server-side current-user dependency.
- Attribute reports and images to the authenticated user; authorize report/image access and uploads.
- Define moderator/admin authorization and basic rate limits.
- Add tests for missing, invalid and valid tokens, cross-user image access, ownership and role rules.

**Likely files:** backend/app/api/deps.py, new auth endpoint/schema/service modules, reports.py, images.py, config.py, User model/migrations; mobile/lib/features/auth, api_client.dart, routing, and secure storage.

**Prerequisites:** Select identity provider and configure development/staging project credentials; decide whether guest access is allowed.

**Deliverables and acceptance:** Protected write routes reject anonymous requests; ownership checks prevent cross-account access; user identity and profile remain stable across sessions; no production secret is committed.

**Testing:** Unit tests for token/role logic, API authorization matrix, mobile login/session widget tests, staged sign-in smoke test.

**Effort / priority:** 4–7 days / P0 before any external beta.

### Roadmap 2 — Complete station and fuel contribution

**Objective:** Let a signed-in contributor add a station and its offered fuels.

**Tasks:**
- Add GET /fuel-types with active catalog and category/metadata.
- Add duplicate proximity endpoint and server-side create validation using PostGIS; do not rely on a client-only duplicate warning.
- Add station-create and station-fuel association transaction, validation, and appropriate COMMUNITY_ADDED/unverified state.
- Decide whether new records appear immediately or wait for moderator review.
- Build Add Station UI for identity, location, station details, offered fuels, duplicate warnings, validation and confirmation.
- Refresh nearby results after creation and handle duplicate/conflict/error responses.

**Likely files:** backend/app/api/v1/endpoints/stations.py or new fuel_types.py, schemas, models/migrations, tests; mobile station repository/models, new add-station UI, router and tests.

**Prerequisites:** Roadmap 1 identity/ownership design; agree station moderation policy.

**Deliverables and acceptance:** Valid station submission creates one station plus selected fuel offerings; proximity duplicates produce a clear warning/conflict; invalid or unoffered values are rejected server-side; added station appears on the map after refresh.

**Testing:** PostGIS duplicate-radius tests, invalid-input/API authorization tests, mobile form validation tests, device submission smoke test.

**Effort / priority:** 5–8 days / P0 for the community MVP.

### Roadmap 3 — Finish discovery and user contribution surfaces

**Objective:** Make the navigation shell useful beyond the map.

**Tasks:**
- Implement Nearby as a list with distance, availability, fuel/category and freshness filters.
- Add station detail/history API if the UI needs complete station state outside nearby results.
- Implement Profile with session details and a user’s reports/stations/images.
- Add report detail/history routes only for views that the product actually needs.
- Remove unused API constants or connect them to implemented API methods.
- Add loading, empty, stale-data, permission-denied, offline and retry states.

**Likely files:** mobile/lib/routing/app_router.dart, new features/nearby and features/profile modules, station repository and models; backend station/report schemas and endpoints.

**Prerequisites:** Authenticated identity and fuel catalog contracts.

**Deliverables and acceptance:** All tabs perform useful work; nearby filters match server results; profile contributions are limited to the signed-in user; station details show current and historical context consistently.

**Testing:** API filter/history tests, widget tests for every tab/state, integration smoke on at least one supported Android device.

**Effort / priority:** 4–7 days / P1.

### Roadmap 4 — Improve report integrity and offline resilience

**Objective:** Make user contributions recoverable and reduce duplicate/abusive data.

**Tasks:**
- Persist pending reports and evidence-upload jobs using Drift/SQLite; use durable file storage for selected evidence.
- Define retry backoff, cancellation, expiry, user-visible queue state, and conflict handling.
- Add report idempotency keys so a lost response does not force a duplicate or ambiguous manual retry.
- Make recent-duplicate protection safe under concurrent requests.
- Add moderation flags, report review/appeal states, and basic per-account rate limits.
- Define station/report correction and evidence deletion/retention behavior.
- Add metrics for failed uploads, verification outcomes, stale availability and abuse signals.

**Likely files:** mobile storage schema/repositories/sync service, report/image API schemas and endpoints, SQL migrations, moderation services, tests.

**Prerequisites:** Roadmap 1 identity and clear retention/moderation decisions.

**Deliverables and acceptance:** Closing or restarting the app does not lose a pending photo; retry never creates a second report; concurrent duplicate submissions follow the intended policy; users can see and recover queued work.

**Testing:** Offline/restart integration tests, concurrent API tests, PostGIS tests, Android network interruption scenarios, storage-failure recovery tests.

**Effort / priority:** 4–7 days / P1 for real-world beta.

### Roadmap 5 — Prepare beta and production operations

**Objective:** Deploy a safe, observable service and deliver installable release builds on the intended platforms.

**Tasks:**
- Create staging and production environments with HTTPS, managed secrets, database migrations, least-privilege roles, backups and tested restore.
- Replace local filesystem storage with private object storage behind the ImageStorage interface; define object lifecycle and deletion.
- Add private evidence access (or a deliberately public/consented policy), abuse controls, privacy notice, data export/deletion and moderation operations.
- Add CI for backend tests, PostGIS integration, Flutter analyze/test, Android release build, dependency/security scans and migration checks.
- Set up structured logs, crash reporting, service metrics, alerts and operational runbooks.
- Choose a unique Android application ID and production signing; verify iOS project, signing, permissions, builds, and physical-device smoke tests.
- Validate station seed data with local operators/field checks; distinguish verified stations from bootstrap samples.
- Load-test nearby queries and upload concurrency; set API and storage quotas and database maintenance/retention.

**Likely files:** Docker/deployment and CI configuration, environment templates, Alembic migrations, storage adapter, Android Gradle config, new iOS project/config, docs and operational runbooks.

**Prerequisites:** Auth, station contribution and privacy/retention decisions; cloud accounts and product signing credentials.

**Deliverables and acceptance:** Reproducible release builds, authenticated production APIs, private/consented evidence handling, tested backup restore, observable service, migration rollback/recovery plan, and completed beta feedback/incident process.

**Testing:** CI gates, security/authorization tests, load tests, backup restore drill, signed Android/iOS release smoke tests.

**Effort / priority:** 8–15 days for Android-focused production groundwork; allow another 4–8 days if iOS target setup is new / P1.

### Essential MVP versus production and optional work

**Essential MVP:** Roadmap 0–3: verified Android build; real user identity; map and useful Nearby list; station add with duplicate checks and server validation; availability reporting and photo evidence; a useful Profile/contribution view; backend authorization and basic abuse protection. If the original Android+iOS objective remains a launch requirement, iOS setup/build moves into MVP scope.

**Real-world beta:** Add Roadmap 4 and the beta subset of Roadmap 5: durable failed-photo recovery, moderation/retention process, HTTPS staging, actual local station-data validation, monitoring and support plan. Do not treat the four seed rows as operationally verified station data.

**Production requirements:** Full Roadmap 5 including private object storage, tested backups/restore, CI/security checks, signed release builds, privacy and deletion processes, performance limits, and operational alerting.

**Optional future enhancements:** Reputation scoring, advanced trust/ranking algorithms, predictive availability, deep analytics and broader geographies. Schema fields for reputation/roles do not mean those features need to be built before the MVP.

## 7. Definition of done

### Working prototype

- A clean developer setup can start PostGIS and backend from documented instructions.
- Android debug app builds and runs against that backend.
- Map loads a nearby station; user can inspect availability, submit a location-validated report, attach evidence and retry a failed photo upload.
- Backend unit tests and applicable PostGIS integration tests pass; Flutter tests/analyze pass.
- Physical Android smoke test is recorded. Prototype clearly uses development identity, sample stations and local storage.

### Completed MVP

- A new user can register/sign in and all contributions are attributed to that identity.
- User can find stations, see fuel/status/freshness, add a station with offered fuels, receive duplicate feedback, submit reports/photos, and inspect their contributions.
- All write and evidence routes apply authorization and basic rate limits; duplicate/retry behavior is deterministic.
- Core screens have loading, empty, permission, API failure and retry states.
- Automated tests cover API behavior, auth/ownership, database spatial rules, image validation, Flutter feature flows and error handling.
- Product scope for Android versus iOS, moderation, and supported geography is documented.

### Ready for real-world beta in Navi Mumbai

- Beta is deployed to HTTPS staging/production-like infrastructure with real identity, non-default secrets, database migrations, backup/restore, monitoring and moderator operations.
- Seeded station locations/offered fuels are field-verified or clearly labeled as unverified; contributors can flag corrections.
- Evidence privacy, consent, deletion and retention policies are implemented; uploads have private access, quotas and cleanup.
- Android field tests cover GPS accuracy, camera/gallery, permission denial, intermittent network, duplicate reports, map loading and accessibility on target devices.
- Beta participants, support/incident owner, rollback process and data-quality review cadence are defined.

### Ready for public production release

- Auth, ownership, role checks and abuse protections pass a security review; no shared development reporter or public-private image ambiguity remains.
- Production image/object storage, retention/deletion, quotas, monitoring, backup and restore procedures are tested.
- Migrations are repeatable from fresh install and upgrade paths; CI gates every release; dependency vulnerabilities and performance limits are reviewed.
- Android has a unique app ID and protected release signing. iOS has valid bundle ID/signing and physical-device validation if cross-platform scope remains.
- Privacy, terms, user reporting/moderation, data deletion, incident response and support processes are approved and operational.
- Release and rollback have been rehearsed; service dashboards and alerts are staffed.

## 8. Immediate next steps

### Current development phase

The repository is at an **informal post-foundation feature-prototype stage**, with map/discovery, reporting, and photo evidence code present. It is not possible to assign a reliable numbered current phase because the implementation plan and Phase 2/3 definitions are absent.

### Five most important tasks

1. Repair the stale Flutter widget test and establish a passing Flutter analyze/test/debug-build baseline.
2. Start Docker Desktop/PostGIS and execute backend unit and integration tests using a disposable test database.
3. Run the physical Android smoke test from README.md and resolve any build, map, GPS, API, camera/gallery, evidence, or retry failures.
4. Decide authentication provider, station moderation behavior, Android-first versus Android+iOS MVP, and whether durable offline submission is required for the MVP.
5. Implement authenticated user identity and route authorization, then build station creation and fuel selection.

### Single task to implement first

**Repair and run the test/build baseline.** Specifically, replace the counter-template test in mobile/test/widget_test.dart with a test of OctaneApp, then run Flutter tests/analyze/build and backend tests against PostGIS. This will expose integration defects before more features are layered on top.

### Estimated remaining effort

- **Android-first MVP:** approximately 20–32 engineer-days from a working toolchain, including verification, authentication, station contribution, useful Nearby/Profile surfaces and test closure.
- **Real-world beta:** approximately 28–43 engineer-days, including durable retry, moderation, staging hardening and field validation.
- **Production-ready Android+iOS release:** approximately 40–60 engineer-days, including operations/security work and iOS setup. Add schedule contingency for account configuration, policy decisions and on-ground station-data validation.

These are planning ranges for one engineer, not commitments. They assume no major architecture change and exclude third-party account approval delays and broad station-data collection.

### Decisions or inputs needed

1. **Identity provider:** Supabase Auth is the documented choice; confirm it or select a replacement and provide a development project when implementation is approved.
2. **Station review policy:** recommended default is to accept community additions as unverified and require moderator review before treating them as trusted.
3. **Launch platform:** the stated objective is Android and iOS, but only Android is present. Confirm whether Android-first MVP is acceptable.
4. **Offline behavior:** recommended MVP can allow manual retry while online; durable queued reports/photos should be required before a field beta.
5. **Old plan/history:** supply implementation_plan.md or the missing Phase 2/3 objectives if exact phase-by-phase reconciliation is required.

## 9. Working-tree and history notes

- Git branch main matches origin/main at commit ef2d813 (working testing making); the visible history contains two commits, with the prior project import at 228bcd2.
- Existing tracked change preserved: mobile/android/app/src/debug/AndroidManifest.xml adds android:usesCleartextTraffic=true for debug LAN testing.
- Existing untracked file preserved: PROJECT_CONTEXT.md, which is a handoff snapshot, not an original phase plan.
- README.md guidance that the manifest does not opt into cleartext is stale for the current checkout. The release manifest has no corresponding cleartext setting.
- Audit output created: PROJECT_PROGRESS_AND_ROADMAP.md. No source, test, dependency, or configuration files were changed, no dependencies were installed, and no commit was made.
