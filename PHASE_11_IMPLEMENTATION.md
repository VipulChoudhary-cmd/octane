# Phase 11 implementation checkpoint · 12 December 2026

Controlled testing only. Private GitHub main received 1adc263. The owner approved the dedicated database login, profile restriction, server storage key and one manual Render Free deployment from that commit. Deployment completed on Render Free. Do not repeat the bootstrap or import. The laptop-independent demonstration remains pending.

Live readback on Octane Free confirmed PostGIS 3.3.7 in extensions, octane revision 20261212_05, nine fuels, four unverified Nerul OSM stations, four sources, one offering, zero application profiles and zero reports. Both anon and authenticated lack schema usage. The migration uses explicit privilege revocations without adding RLS. Confirm email is off, so sign-in does not establish email ownership. Email/password signup remains enabled. The private octane-evidence bucket accepts JPEG, PNG and WebP up to 2,097,152 bytes.

| Stage | Result | Remaining |
|---|---|---|
| 11A readiness and source | [43 local cases passed](PHASE_10_5A_ACCEPTANCE_REPORT.md). Private main push verified | Further commits need separate approval |
| 11B database | Hosted schema, isolation, approved transfer and runtime connection verified | Authenticated user flows pending |
| 11C authentication | Confirm email disabled and setting verified | Check existing, unconfirmed and new accounts |
| 11D evidence | Local tests passed and private bucket verified | Test object lifecycle and measure usage |
| 11E backups | Hosted database backup and offline PostgreSQL 17 restore passed | Private object backup and recovery |
| 11F hosting | Render Free Blueprint and production configuration prepared | [Live on Render Free](https://octane-nerul.onrender.com/ready). Restart and cold start checks pending |
| 11G Android | Signed universal release built, v2 signature and two encrypted local key copies verified | Independent key backup and installed device certificate check |
| 11H verification | Local tests and guides completed | Cloud smoke, physical smoke and [Phase 12 plan](PHASE_12_TESTING_PLAN.md) execution deferred |

## Hosted service

The Render Hobby workspace had no payment card, no pending charges and zero reported usage before deployment. The Blueprint created one Free Docker service, octane-nerul, for synkline/octane main at 1adc263. Code deployments and Blueprint sync are manual. The API base is https://octane-nerul.onrender.com/api/v1. Readiness, liveness, database health, nearby search, nine catalog fuels and all four detail reads passed over HTTPS. The station IDs and names matched the approved export. All four remained unverified, with one offering in total. Missing and malformed sessions both returned 401. These checks did not exercise storage credentials, signed-in writes, admin actions or a device.

## Connection checks

Public Auth returned ES256, signup enabled and automatic email confirmation. Anonymous Data API selection of the octane schema returned HTTP 406 PGRST106. Public-key bucket listing returned an empty array on an empty bucket, which cannot prove object isolation. Verify with a disposable fixture after approval.

The default Windows trust store rejected the session pooler. The backend now uses the Supabase database CA for asyncpg, psycopg2 and pg_dump. Both Windows and the local Linux deployment image verified the pooler hostname over TLS 1.3. The full backend suite passed again after the CA change.

PostgreSQL 17.12 accepted the restricted octane_runtime login over the session pooler. Six connections maximum. The local FastAPI process using hosted data returned 200 for readiness, health and nearby, and 401 for anonymous profile access. SQL confirmed four stations within 5 km and nine fuels. The login cannot update profile roles. A hosted BEFORE INSERT trigger named runtime_profile_guard forces USER for this login. An attempted ADMIN insert returned USER and was rolled back. This guard is a database deployment step outside Alembic. Preserve it on restore. No global role or Windows account is needed to decrypt the portable recovery file. A dedicated server key was created and entered directly in Render. The owner will register through the APK.

## Audit and data

The latest encrypted database-only archive is D:\Octane_Backups\cloud-20261212T162556Z\database.dump.enc (50,675 bytes). SHA-256 0388c818d69c45d1ac5f60b22aff79f0ed8a2025039b04278a1ff55c387cfee3. An isolated restore on standard PostgreSQL 17 omitted 113 unsupported pg_attver column settings from the in-memory SQL only. The encrypted original is unchanged. Restored revision 20261212_05, 9 fuels, 4 stations, 4 source records, 1 offering, 0 profiles and 0 image records. The earlier archive predates the profile guard. Neither contains role passwords, grants, Auth identities or object bytes.

Original main HEAD matched synkline/octane at 1020172. Working tree initially clean. The owner changed the initially public repository to private. Anonymous lookup subsequently returned 404. Git read recovered after a temporary 403. The owner subsequently approved one Phase 11 commit and push to main and confirmed no auto-deployment. Git used a per-command ownership exception. A pattern and configured-value check covered current project files and 303 distinct non-vendored blobs across 10 reachable commits. Historical matches reviewed included placeholder settings, synthetic JWT test values and a Flutter controller variable. No actual privileged credential identified. No history rewrite. The check excludes vendor dependency internals and cannot establish absence of secrets in unreachable history, external forks or past logs. Rotate affected secrets immediately if exposure is later confirmed. Environment, private data, .local, key.properties, keystores, APKs, dumps and uploads stay outside the deployment commit.

Local PostgreSQL 16.4 / PostGIS 3.4. Pre-upgrade custom dump in D:\Octane_Backups\before11-20261212161434 had matching container and Windows SHA-256. Restored into octane_11clone_test. Database comparison detected different rendering of array casts in the restored eligibility view. Direct comparison of the development database before and after showed the view hash unchanged. Existing row fingerprints, source records, IDs and relationships matched. Revision 20261210_04 → 20261212_05 adds deletion request, requester, reason and completion, enforces hidden tombstones and unique bucket/key. No reset or production write.

The new bootstrap ran twice on octane_11fresh_test, including one empty installation. It validated 9 catalog fuels, 3 geography columns, 3 GiST indexes, 22 foreign keys, unique object index, advisory lock and availability view. It excludes station seeds. A rehearsal exposed a legacy column-order discrepancy. Transfer now names every column and verifies exact re-export before commit.

| Development records | Hosted pilot | Decision |
|---|---:|---|
| 9 fuels | 9 | Catalog from base SQL, verify identifiers |
| 4 OSM stations and 4 sources | 4 + 4 | Preserve IDs and provenance, never auto-verify |
| 4 synthetic stations | 0 | Exclude despite development trust flags |
| 13 offerings | 1 | Only supported OSM association. Three stations have unknown offerings |
| 1 profile | 0 pending review | Resolve subject mapping privately before opening sign-in. Preserve local profile |
| Reports, items, evidence, suggestions, receipts and audit | 0 | All empty locally |

The approved catalog and OSM subset above were transferred. The local profile and synthetic stations remain local. A saved Nerul OSM dry run found 4 unchanged, 0 new, 0 updates and 0 conflicts. No scheduled import.

## Storage and reliability

One report attachment remains unique, including after deletion. Local files are the development default. In production FastAPI proxies private objects through moderation and owner checks. File input capped at 8 MiB plus 64 KiB multipart overhead. Render configuration caps decoded pixels at 16 million and one decode at a time. JPEG, PNG and WebP are decoded, oriented and stripped of metadata, with one necessary sanitizing re-encode. Oversized results use JPEG quality steps and dimension reduction. The hard limit is 2,000,000 bytes. Synthetic 2600 × 2000 noise images produced 1,500,907 bytes from JPEG, 1,501,003 from PNG and 1,500,915 from WebP in a measured run. PNG input exceeded the HTTP limit and was tested directly at the processor. Physical camera sizing is pending.

Database-tracked capacity is 1,000,000,000 bytes with a 50,000,000 byte reserve. Review usage at 80% and 95%. Roughly 633 images of 1.5 MB fit in the accessible budget if otherwise empty. Each proxy retrieval consumes both storage egress and Render outbound bandwidth. At 1–2 MB, 5 GB corresponds to about 2,500–5,000 one-way transfers before other traffic. Deletion cannot reclaim past bandwidth. No thumbnails or paid transformations. Galleries remain paginated, admin previews are opened individually, and byte routes prohibit HTTP caching. Already downloaded copies can remain.

PostgreSQL serializes capacity checks through storage save and commit under an advisory transaction lock. Visible, hidden and pending images count. A 507 leaves the report intact and queued photo retryable. A 410 prevents replay of a removed attachment. No automatic deletion. Known database failures compensate new objects. A lost commit acknowledgment requires checking references before cleanup. An unavailable database or ambiguous cloud upload may leave an orphan. Reconcile manually. Application checks cannot measure other project use or guarantee provider capacity.

Deletion requires a trusted role, matching confirmation ID and reason. First transaction hides and audits the request. A second row lock serializes retries. The adapter removes the object and verifies absence before completion is committed and audited. Failure or interruption leaves a hidden, charged pending row. Retrying after object removal is safe. Removal never changes the underlying report. Real storage responses and bytes reclaimed remain unverified. Tests used disposable local images only.

## Regression evidence

From D:\octane, use the actual isolated local URL in the environment. Never log private values.

~~~powershell
docker compose config -q
docker compose up -d --no-recreate
docker compose exec -T backend python -m compileall -q app scripts tests migrations
docker compose exec -T backend env TEST_DATABASE_URL=$env:TEST_DATABASE_URL pytest -v -p no:cacheprovider --tb=short
docker compose exec -T backend env TEST_DATABASE_URL=$env:TEST_DATABASE_URL pytest -q -p no:cacheprovider -m postgis --tb=no
docker compose exec -T backend env TEST_DATABASE_URL=$env:TEST_DATABASE_URL pytest -q -p no:cacheprovider -m concurrency --tb=no
docker compose exec -T backend env TEST_DATABASE_URL=$env:TEST_DATABASE_URL python -m tests.phase10_live_smoke
docker compose exec -T backend python -m tests.phase8_live_smoke
docker compose exec -T backend python -m tests.phase9_live_smoke
docker compose exec -T backend python -m scripts.import_osm_stations --input data/osm/nerul-2026-12-10.json --dry-run --report-prefix data/osm/phase11-dry-run
Set-Location mobile
flutter pub get --offline
flutter analyze --no-pub
flutter test --no-pub --reporter expanded
flutter build apk --debug --no-pub
~~~

| Verification | Baseline | Final |
|---|---:|---:|
| Backend | 347 | 370 |
| PostGIS subset | 192 | 206 passed, 164 deselected |
| Concurrency subset | 9 | 15 passed, 355 deselected |
| Flutter | 134 | 141 |
| Analyzer issues | 0 | 0 |
| Development HTTP groups | 38 + 28 OSM | 38 + 28 OSM |
| Isolated authenticated/admin HTTP | 15 | 15 including restart and database outage probes |

No failed or skipped cases in final full suites. One FastAPI/Starlette test-client deprecation warning. Raw local logs include .local/11baseline.log, 11done.log, 11newflutter.log, 11newanalysis.log and 11newapk.log. The local service used the existing Compose image and bind-mounted code. The deployment Dockerfile built locally. A 512 MiB container running as UID 10001 returned HTTP 200 for liveness and HTTP 401 for anonymous profile access. Render guest smoke checks passed. Synthetic JWT and widget coverage cannot establish provider registration or device behavior.

Manual full backup D:\Octane_Backups\20261212T105455946958Z passed re-verification. pg_restore with schema selection into octane_11restore_test matched records. Empty development evidence inventory. A separate synthetic file test checked checksums, corruption and missing objects. No complete disaster recovery or authentication restoration claim. See [recovery guide](BACKUP_AND_RECOVERY_GUIDE.md).

Earlier debug build: mobile/build/app/outputs/flutter-apk/app-debug.apk, 228,617,316 bytes, SHA-256 35DC7419CE190DCB41E32BD4154BAECB04D67532C9C28E153F608476CEAB4130. Package com.example.octane 0.1.0+1. The local debug certificate differs from the release certificate. No installed-device comparison or installation. Physical smoke NOT RUN. All 39 Android and 13 Nerul cases deferred. No real administrator promoted.

Signed pilot release .local/releases/octane-0.1.0-1.apk, 95,249,669 bytes, SHA-256 d56afa438a24110e834cb3ef10deae03c36093d6494205fc19215d5e11099ec1. Package com.example.octane version 0.1.0+1. Android SDK signature verification passed and the certificate matches both protected key copies. Cleartext traffic disabled. The ARM64, ARMv7 and x86_64 libraries include the deployed Render URL and Supabase project reference. The owner will register on-device. Check icons on-device due to a Cupertino font warning. Both signing copies remain on the same laptop.

## Progress

Six of eight milestones verified (75% floor). Readiness, application implementation, local database rehearsal and local regression with recovery passed. Approved data publication and the signed release are complete. Hosted storage and end-to-end authenticated cloud integration remain partially verified. This is a checkpoint estimate, not stage acceptance. Ten-workstream baseline retained conservatively at 77% with no hosted or physical credit. No paid resources or charges initiated. See [deployment guide](DEPLOYMENT_GUIDE.md) for free-tier checks, approvals and operations. Phase 12 has not begun.
