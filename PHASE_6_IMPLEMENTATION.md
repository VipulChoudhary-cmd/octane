# Phase 6 — Community fuel station mapping and contribution

Implemented and checked **2026-12-10 (Asia/Calcutta)**. Scope: Android student project, Nerul, ₹0 services, local FastAPI/PostgreSQL/PostGIS and Supabase Auth. No Phase 7 work or commit was performed.

## 1. Executive summary

Authenticated users can add an unmapped station with offered fuels, precise foreground GPS, a MapLibre location selection and explicit nearby-station review. Contributions are stored atomically as `source=COMMUNITY`, `is_verified=false`, `verification_status=COMMUNITY_ADDED` (the existing unverified state). They immediately participate in public nearby discovery. Offered fuels initially have UNKNOWN availability and no availability report.

**Phase 6 engineering completion estimate: 95%.** Scoped implementation and automated checks are complete; physical Android acceptance remains. Overall student-project estimate: **57%**, using the existing ten-workstream method described in §20. These are progress estimates, not coverage or field-verification percentages.

The user's Phase 6 instruction authorizes development progression despite the earlier Phase 5.5 hold. **Phase 5.5 is conditionally complete for development progression, with physical-device acceptance pending.** Its historical reports and results remain unchanged.

## 2. Implemented functionality

- Public database-driven active fuel catalog with metadata, stable UUIDs and server contribution-policy values.
- Public PostGIS duplicate candidate lookup with name/operator signals, distance bands and inspectable address/coordinates.
- JWT-protected station creation; backend-owned contributor identity; strict input validation; atomic station and offered-fuel insertion.
- Separate configurable station GPS, effective-distance, duplicate and development-scope policy.
- Functional Add tab with guest login/register prompt, loading/retry states, multiple fuel selection, current GPS accuracy, tap-to-select MapLibre marker and recenter.
- Two-step review/create workflow; explicit confirmation for each distinct nearby candidate; obvious duplicates blocked both on the server and in the form.
- Recoverable errors retain form values. Writes never automatically replay after authentication or ambiguous network failures. Account changes clear contribution data and discard old asynchronous results.
- Community additions appear in existing nearby queries. Unverified markers have a translucent amber fill/amber outline; verified markers retain the existing flame color. Map legend and station-sheet label distinguish them. Station sheets scroll for larger fuel selections and have a close button.

## 3. Architecture and design decisions

Existing Riverpod, Dio, GoRouter, LocationService, MapLibre annotations, SQLAlchemy geography models, fuel relationships, local profiles and Supabase JWT validation are reused. No dependency or paid service was added. Fuel definitions remain in PostgreSQL, not a Flutter list.

The new `source` field separates provenance from trust. `LEGACY` means historical provenance is not known; `SEED` identifies the four known bootstrap IDs; `COMMUNITY` is assigned exclusively by the creation endpoint; `OSM` reserves a future importer value. This phase does not implement import or moderation. Existing timestamps, operator, address, geography, creator and verification fields already meet the remaining data requirements.

Catalog responses include the contribution policy so Flutter does not maintain a second set of geographic thresholds. Flutter performs helpful accuracy/scope checks; PostGIS remains authoritative for distance and duplicates. Every create rechecks current candidates independently of the earlier review request.

## 4. Files created and modified

Created:

- `backend/app/api/v1/endpoints/fuel_types.py`
- `backend/app/schemas/fuel_type.py`
- `backend/app/services/station_contributions.py`
- `backend/migrations/versions/20261210_02_station_source.py`
- `backend/tests/test_station_contributions.py`
- `mobile/lib/features/stations/add_station_screen.dart`
- `mobile/lib/features/stations/station_contribution.dart`
- `mobile/lib/features/stations/station_location_picker.dart`
- `mobile/lib/features/stations/station_verification_label.dart`
- `mobile/test/add_station_test.dart`
- `README.md` (the root README referenced by older reports was absent from this checkout)
- This report.

Modified:

- `.env.example`: documented optional station policy settings.
- Backend `app/core/config.py`, `app/models/fuel_station.py`, `app/schemas/station.py`, `app/api/v1/endpoints/stations.py`, `app/api/v1/router.py`.
- `backend/init-scripts/01-init-postgis.sql`, `02-seed-data.sql`: fresh-schema source column and unverified fresh development examples.
- Mobile `core/network/api_endpoints.dart`, station model/repository, map screen and router.
- `mobile/README.md`, `PROJECT_CONTEXT.md`, `PROJECT_PROGRESS_AND_ROADMAP.md`.

Ignored local artifacts include the pre-migration backup, preservation script, offline migration SQL, existing public mobile define file and built APK. No `.env`, secret or backup is added to version control. Initial Git status was clean; no existing uncommitted edits were overwritten.

## 5. Database schema changes

Alembic revision **`20261210_02`**, after `20261210_01`, adds only `fuel_stations.source VARCHAR(32) NOT NULL DEFAULT 'LEGACY'` and check constraint `ck_station_source` for `LEGACY`, `SEED`, `COMMUNITY`, `OSM`. Four known bootstrap UUIDs without a contributor are classified as SEED. All other historical sources remain LEGACY.

No table, row, relationship, spatial column, spatial index, profile, report, report item or evidence metadata is removed or rewritten. Verification flags/statuses and timestamps are untouched. The existing geography GiST index remains available to the unwrapped `ST_DWithin` station-column queries.

Fresh seed SQL now inserts unverified SEED examples. Its `ON CONFLICT (id) DO NOTHING` preserves existing flags. The current development database already had four `true/VERIFIED` flags from earlier phases; those remain unchanged. **Those historical flags are not new field-verification evidence.** The sample listings still require manual verification. Proximity during station creation never verifies existence.

## 6. Migration instructions and verification results

The local development database has **already been upgraded** to `20261210_02 (head)` in this task. No additional local migration action is required. Other checkouts/databases need a backup followed by:

```powershell
docker compose up -d db backend
docker compose exec -T backend alembic upgrade head
docker compose exec -T backend alembic current
```

Alembic in this repository evolves the bootstrap schema; it is not an empty-database installer. Fresh databases run the two init SQL scripts, then Alembic. Do not reset volumes or rerun a database initializer over a configured database. Like the identity revision, this provenance migration is forward-only: rollback requires restoring a backup.

Actual checks:

| Database/check | Result |
|---|---|
| `octane_phase6_test`, newly created from current init/seed scripts | All migrations to head passed; full suite ran here |
| Existing `octane` development DB | `20261210_01` → `20261210_02` passed |
| Existing-row preservation on `octane` | Hashes of all seven business tables matched before/after when excluding only the additive source field |
| Historical-data clone `octane_phase6_upgrade_test` | Cloned from existing `octane_phase55_upgrade`; migration and full-row comparison passed, including one historical report, report item and image metadata record |
| Original historical clone | Untouched |
| Offline migration SQL / Python compilation / Compose configuration | Passed |

Development counts stayed: 1 profile, 4 stations, 9 fuels, 12 offerings, 0 reports, 0 report items, 0 images. The historical clone retained 1 profile, 4 stations, 9 fuels, 12 offerings, 1 report, 1 report item and 1 image. Evidence file bytes were not modified by the migration; the comparison checked database metadata and relationships.

Backup: ignored `.local/backups/phase6-before.sql` (23,097 bytes at creation). Main commands used from repository root:

```powershell
docker compose exec -T db pg_dump -U postgres -d octane | Set-Content -LiteralPath '.local/backups/phase6-before.sql' -Encoding utf8
docker compose exec -T db createdb -U postgres octane_phase6_test
Get-Content -LiteralPath 'backend/init-scripts/01-init-postgis.sql' -Raw | docker compose exec -T db psql -v ON_ERROR_STOP=1 -U postgres -d octane_phase6_test
Get-Content -LiteralPath 'backend/init-scripts/02-seed-data.sql' -Raw | docker compose exec -T db psql -v ON_ERROR_STOP=1 -U postgres -d octane_phase6_test
docker compose exec -T backend env DATABASE_URL=postgresql+asyncpg://postgres:postgres@db:5432/octane_phase6_test alembic upgrade head
Get-Content -LiteralPath '.local/verify_phase6_migration.py' -Raw | docker compose exec -T backend python - before
docker compose exec -T backend alembic upgrade head
Get-Content -LiteralPath '.local/verify_phase6_migration.py' -Raw | docker compose exec -T backend env DEBUG=false python - after
docker compose exec -T db createdb -U postgres -T octane_phase55_upgrade octane_phase6_upgrade_test
Get-Content -LiteralPath '.local/verify_phase6_migration.py' -Raw | docker compose exec -T backend env DATABASE_URL=postgresql+asyncpg://postgres:postgres@db:5432/octane_phase6_upgrade_test DEBUG=false python - before
docker compose exec -T backend env DATABASE_URL=postgresql+asyncpg://postgres:postgres@db:5432/octane_phase6_upgrade_test alembic upgrade head
Get-Content -LiteralPath '.local/verify_phase6_migration.py' -Raw | docker compose exec -T backend env DATABASE_URL=postgresql+asyncpg://postgres:postgres@db:5432/octane_phase6_upgrade_test DEBUG=false python - after
docker compose exec -T backend python -m compileall -q app migrations
docker compose exec -T backend alembic upgrade head --sql > .local/phase6-migrations.sql
docker compose config -q
```

The preservation helper stored hashes/counts, not profile contents, in a container-local temporary snapshot. It is an ignored local diagnostic, not a required app component.

## 7. API endpoint documentation

All paths use `/api/v1`; the running OpenAPI contract is at `/api/v1/docs`.

| Endpoint | Authentication | Behavior |
|---|---|---|
| `GET /fuel-types` | Public | Active database fuel rows ordered by display order/name/ID; includes contribution policy |
| `GET /stations/duplicates` | Public | Required latitude/longitude/name/brand; returns nearby candidates and distances |
| `POST /stations` | Verified Supabase user JWT | Creates one unverified community station and offered-fuel associations; 201 |
| `GET /stations/nearby` | Public, preserved | Adds `is_verified` and `source` to existing station fields; community rows included |

`POST /stations` accepts only name (trimmed 2–255 chars), brand/operator (1–128), address/locality (3–1000), finite station/reporter coordinates in geographic range, positive finite `gps_accuracy_meters`, 1–100 unique active fuel UUIDs, and optional unique `confirmed_distinct_station_ids` (up to 100). Required fields cannot be omitted. Duplicate fuel UUIDs are rejected rather than silently normalized. Unknown/inactive fuels return 422.

Errors follow the existing `detail` convention: 401 missing/invalid/expired identity with Bearer challenge; 422 invalid fields/GPS/distance/scope/fuels; 409 duplicate review conflict with structured candidates. Existing profile collisions/configuration/key-service failures retain their 409/503 behavior. Unhandled storage/database failure rolls back the station transaction and returns a server error.

## 8. Example request and response payloads

Illustrative station/profile IDs and timestamps below are not development contributions created in this task. Fuel UUIDs are from the existing catalog. This catalog example abbreviates the active fuel array to one item:

```json
{
  "fuel_types": [{
    "id": "00000000-0000-0000-0000-000000000001",
    "code": "PETROL", "name": "Petrol (Regular)", "category": "CONVENTIONAL",
    "description": "Standard unleaded petrol (RON 91)", "metadata": {}, "display_order": 1
  }],
  "station_creation_policy": {
    "max_gps_accuracy_m": 35, "max_effective_distance_m": 150,
    "duplicate_strong_m": 30, "duplicate_review_m": 100,
    "scope_south": 19.015, "scope_north": 19.055,
    "scope_west": 72.995, "scope_east": 73.035,
    "scope_description": "Configurable Nerul development rectangle; not an administrative boundary"
  }
}
```

`POST /api/v1/stations`, `Authorization: Bearer <user access token>`:

```json
{
  "name": "Community Nerul Demo", "brand": "Example operator", "address": "Nerul locality",
  "latitude": 19.049, "longitude": 73.027,
  "reporter_latitude": 19.049, "reporter_longitude": 73.027,
  "gps_accuracy_meters": 5,
  "fuel_type_ids": ["00000000-0000-0000-0000-000000000001"],
  "confirmed_distinct_station_ids": []
}
```

201 response:

```json
{
  "id": "60000000-0000-4000-8000-000000000001",
  "name": "Community Nerul Demo", "brand": "Example operator", "address": "Nerul locality",
  "latitude": 19.049, "longitude": 73.027, "distance_m": 0,
  "verification_status": "COMMUNITY_ADDED", "is_verified": false, "source": "COMMUNITY",
  "created_by": "60000000-0000-4000-8000-000000000002",
  "created_at": "2026-12-10T11:00:00Z", "updated_at": "2026-12-10T11:00:00Z",
  "fuel_types": [{
    "id": "00000000-0000-0000-0000-000000000001", "name": "Petrol (Regular)",
    "category": "CONVENTIONAL", "availability_status": "UNKNOWN", "freshness": null, "reported_at": null
  }]
}
```

Duplicate review query: `GET /api/v1/stations/duplicates?latitude=19.049&longitude=73.027&name=Community%20Nerul%20Demo&brand=Example%20operator`.

A conflict contains the same candidate shape as the public review response:

```json
{
  "detail": {
    "code": "STATION_DUPLICATE_REVIEW",
    "message": "Review nearby stations and explicitly confirm this is a distinct station.",
    "candidates": [{
      "id": "60000000-0000-4000-8000-000000000003", "name": "Nearby example",
      "brand": "Another operator", "address": "Nearby Nerul locality",
      "latitude": 19.049, "longitude": 73.0274, "distance_m": 42,
      "verification_status": "COMMUNITY_ADDED", "is_verified": false, "source": "COMMUNITY",
      "strength": "POSSIBLE", "name_matches": false, "brand_matches": false, "blocks_creation": false
    }]
  }
}
```

For a legitimate distinct station, include that candidate UUID in `confirmed_distinct_station_ids` on a subsequent deliberate submission. A candidate with `blocks_creation=true` cannot be overridden. A newly appearing candidate causes another conflict even if earlier candidates were acknowledged.

## 9. Geographic validation rules

Station-only defaults, all configurable in the backend and returned with the catalog:

| Setting | Default |
|---|---:|
| `STATION_MAX_GPS_ACCURACY_M` | 35 m; must be positive and finite |
| `STATION_MAX_EFFECTIVE_DISTANCE_M` | 150 m |
| `STATION_SCOPE_SOUTH` / `STATION_SCOPE_NORTH` | 19.015 / 19.055 latitude |
| `STATION_SCOPE_WEST` / `STATION_SCOPE_EAST` | 72.995 / 73.035 longitude |

PostGIS geography `ST_Distance` calculates metres between the selected station point and current reporter point. `effective=max(0, raw−accuracy)` must be ≤150 m by default. At accuracy 35 m, 184 raw metres passes and 186 fails in real PostGIS tests. The selected station must lie inside the inclusive development rectangle; the nearby reporter can be just outside it if the distance rule passes.

**Geographic assumption:** no authoritative Nerul polygon/configuration existed. This explicit approximate rectangle includes the existing development anchors but may include neighboring areas and omit parts of Nerul. It is not derived from the nearby-search radius and is not an administrative boundary. Review/replace it before OSM import or broader use. Client GPS can be spoofed; distance/accuracy are abuse heuristics, not proof of existence.

Availability-report rules are unchanged: maximum accuracy 35 m, the existing effective-distance formula, VERIFIED ≤50 m, POSSIBLE ≤150 m, MISMATCH beyond, and existing per-user five-minute duplicate protection. Station policy settings do not modify report policy settings.

## 10. Duplicate detection rules

- `STATION_DUPLICATE_STRONG_M=30`: candidates at ≤30 m are STRONG.
- `STATION_DUPLICATE_REVIEW_M=100`: candidates beyond 30 through 100 m are POSSIBLE; beyond 100 m no proximity warning.
- Unicode NFKC, case folding and retaining alphanumeric characters normalize names/operators. Matching both normalized name and operator inside the strong band blocks creation, including with acknowledgement.
- Distance alone does not establish identity. Differently identified stations, even inside 30 m, may proceed only after the actual candidate IDs are explicitly confirmed distinct. Possible-band candidates also require confirmation.
- The server repeats checks during POST. Acknowledging arbitrary IDs does not bypass actual candidates. No merging is performed.

This is intentionally a conservative accidental-duplicate heuristic. Different real stations with identical name/operator within 30 m need future review; spelling changes can evade name matching. Two simultaneous submissions can both check before either commits. No spatial lock, station idempotency key, automatic POST retry or concurrency infrastructure was added. Comprehensive hardening belongs to Phase 10.

## 11. Authentication and authorization behavior

Guests can read the catalog, duplicate candidates, nearby stations, fuel state and public evidence. Only validated non-anonymous Supabase user JWTs can create stations. The existing signature/issuer/audience/expiry/subject verifier and local profile resolver determine `created_by`.

The strict creation schema rejects client `created_by`, `user_id`, `role`, `source`, `is_verified` and `verification_status`. Metadata cannot promote local roles. Ordinary users have no station edit/delete/verify endpoints. Public nearby/duplicate responses omit contributor identity; the creation receipt returns the authenticated contributor's local ID. Existing report/photo ownership and public sanitized evidence behavior remain covered by regression tests.

Flutter obtains the latest access token through the existing API client, without a service-role key. An account change clears the form/review state and invalidates old asynchronous work. Already-dispatched requests can still complete under their original identity, but their result cannot complete a different account's form. No secret configuration was changed or committed.

## 12. Flutter user workflow

1. Open **Add**. Guests see Log in/Register and can continue using public browsing.
2. After login the form loads the backend fuel catalog and current foreground GPS. Permission denial, permanently denied access, disabled location and acquisition failure have recovery guidance/settings access.
3. Enter station name, brand/operator and address/locality; select one or more offered products.
4. Check GPS accuracy; tap the MapLibre map to select the station. Refresh GPS without moving the selection or use **Recenter on me**. Selected coordinates and the supported development scope are displayed.
5. **Review station** refreshes GPS and retrieves duplicates. Inspect a candidate's name, operator, address, coordinates, distance and verification label. Confirm each only if the proposed station is distinct. An obvious duplicate has no override.
6. **Create unverified station** reacquires GPS and submits once. Controls prevent repeated taps. Backend scope, distance, GPS and validation messages are shown. A changed candidate list requires a new confirmation; network uncertainty tells the user to inspect the map before deliberately retrying.
7. Success explains unverified status/UNKNOWN availability, invalidates the map provider and returns to the map. Normal nearby discovery finds the new station; its sheet retains existing report and evidence actions.

Form data is retained across recoverable API/network errors, but not account changes, leaving/recreating the route, or process death. No durable offline contribution queue exists.

## 13. Automated test results

**Backend: 130 passed, zero failed/skipped/deselected**, including **46 real PostgreSQL/PostGIS cases** (16 existing + 30 Phase 6). Phase 6 adds 54 cases: 24 schema/configuration checks and 30 real-database API/spatial cases. Tokens in integration tests are synthetic, not live Supabase sessions.

New coverage includes active/public catalog metadata, successful creation, local ownership/default USER role, guests/invalid/expired tokens, coordinates, missing/blank/oversized text, invalid/nonfinite/poor accuracy, reporter distance, unsupported scope, unknown/inactive/empty/duplicate fuels, forbidden privileged fields, duplicate bands and normalized identity, wrong confirmation IDs, legitimate distinct stations, unverified defaults, exact fuel associations, UNKNOWN nearby availability, and rollback on a real PostgreSQL foreign-key insertion failure after catalog validation.

**Flutter: 34 passed, zero failed**, including 18 new Phase 6 cases. Coverage includes guest gating, catalog loading/recovery, form/empty-fuel validation, multiple selections, GPS accuracy and permission guidance, selection/recenter invalidating review, duplicate inspection/confirmation/blocking, successful submission, repeated-tap prevention, 409 candidate refresh, 401 guidance, API validation recovery, no automatic retry after uncertain network failure, stale account results, unverified labels and repository payload/auth behavior.

Native GPS/map widgets are replaced with test doubles in these contribution tests. They do not verify real map taps, permission dialogs, GPS accuracy or phone network behavior.

## 14. Regression test results and exact commands

From repository root:

```powershell
docker compose exec -T backend env TEST_DATABASE_URL=postgresql+asyncpg://postgres:postgres@db:5432/octane_phase6_test pytest -q -p no:cacheprovider --tb=short
git -c safe.directory=D:/octane diff --check
```

Final backend run: **130 passed in 5.19 s**. One third-party Starlette/httpx deprecation warning remains. Existing report thresholds, per-user duplicate guard, profile race handling, image ownership/storage/retry, health, nearby distance/freshness tests all passed. SQL/spatial tests ran on the separate migrated test DB, not development data.

From `mobile`:

```powershell
flutter pub get
flutter analyze
flutter analyze --no-pub
flutter test --no-pub --reporter expanded
```

Dependency resolution passed with existing versions; newer package notices did not cause upgrades. Final analysis: **No issues found**, zero errors/warnings/info. Full Flutter tests passed after the last source refinement. `git diff --check` passed (Git's CRLF normalization notices are not whitespace errors).

Failures encountered and resolved: six initial new spatial tests had an ambiguous overloaded `ST_Project` test query; explicit double-precision projection arguments fixed those fixtures. Initial Flutter analysis reported 21 style/async-context lint notices, then one redundant const after automated fixes; all were corrected. Docker initially required named-pipe access outside the sandbox, and a sandboxed Flutter command stalled before output; authorized reruns succeeded. No test assertion or report validation rule was weakened.

## 15. Android build results

From `mobile`:

```powershell
flutter build apk --debug --no-pub --dart-define-from-file=../.local/mobile-defines.json
```

Build result: **PASSED**, `assembleDebug` completed in **57.2 s**. Artifact: `mobile/build/app/outputs/flutter-apk/app-debug.apk`, **227,568,339 bytes**. A Java native-access warning was nonfatal. This is a debug APK, not a release-signed/store build. The existing ignored define file was reused; only public Supabase values and the local API address belong in it. No Phase 6 APK has been installed or physically tested in this task.

Live local HTTP smoke checks also passed: `/health` was healthy, `/api/v1/fuel-types` returned 9 active fuels and the 35 m policy, and the public nearby query returned the existing 4 stations with SEED provenance. No live write was made to the development DB for this smoke check.

## 16. Known limitations

- Approximate rectangle rather than an authoritative Nerul boundary; seed verification flags are historical development data.
- Client-reported GPS is not trustworthy proof of station existence. Community additions appear immediately with explicit unverified labels; there is no moderation dashboard.
- Duplicate identity is heuristic; concurrent creates and responses lost after commit remain ambiguous. Users must inspect nearby results before deliberate retry. No automatic merging or retry.
- Fuel catalog/policy cache lasts for the active Add screen; server validation is always current. If administrators change policy/catalog while a form is open, server errors can require reopening/reloading the form.
- Forms are in memory; no durable queue. Existing fixed SQL freshness windows and report duplicate concurrency limitations remain as documented in Phase 5.5.
- Map tiles/styles require Internet and existing free providers; the API must be reachable from the phone. Native map selection and lifecycle behavior require physical acceptance.

## 17. Remaining Phase 6 manual testing

Use the new debug APK with laptop and phone on a network that reaches the local API. If the laptop IP changes for a hotspot/field visit, update the ignored define file and rebuild/reinstall; do not expect the home LAN address to work remotely.

1. As a guest, browse seeded stations and open Add; verify clear login/register prompt and guest navigation.
2. Log in, open Add, deny location once and recover through foreground permission/settings. Check GPS accuracy and refresh/recenter at Nerul.
3. Tap/pan/zoom the real MapLibre map, verify the single selected marker and displayed coordinates, then recenter. Rotate/background/resume and verify the marker remains usable.
4. At a real previously unmapped station inside the development boundary, enter accurate details and multiple offered fuels. Review candidates, inspect their addresses/coordinates and confirm only actual distinct locations. Do not create fake listings for testing.
5. Submit once; observe confirmation, returned map, amber unverified marker, clear unverified details label and UNKNOWN fuels. Verify it remains discoverable after app restart and guest browsing.
6. Attempt the same station again: review and server create must reject the obvious duplicate. Check a legitimately distinct nearby station only where such a station actually exists.
7. Check poor GPS/out-of-scope/distant-marker errors, network failure retaining fields, no automatic replay, and session expiry/login handling. For an ambiguous network result, inspect the map before trying again.

All Phase 6 physical checks are **unverified** until observed; widget and PostGIS results do not substitute for them.

## 18. Deferred Phase 5.5 acceptance checks

Still pending, per the user's explicit development authorization:

- Physical GPS accuracy at a seeded station.
- Phone availability report and its current-state update.
- Physical camera and gallery evidence upload.
- Five-minute duplicate report rejection on the phone.
- Location denial and recovery.
- Logout and guest browsing.
- Email confirmation callback.
- Token refresh after expiry.

Previously user-reported login/profile/session restoration and previous APK install evidence are historical results, not rerun/extended acceptance claims here. See the unchanged Phase 5.5 reports for their evidence.

## 19. Phase 6 completion and status distinctions

| Classification | Status |
|---|---|
| Implemented | All scoped Phase 6 API, database, Add screen and map-status behavior |
| Automatically verified | Full backend suite, Flutter dependencies/analysis/tests, debug APK, compilation/configuration/whitespace checks |
| Real integration verified | PostgreSQL/PostGIS creation, ownership, distances, duplicates, rollback, discovery and three migration paths |
| Physically verified | No new Phase 6 device behavior; manual checklist remains |
| Blocked | No implementation blocker remains; physical observations require the user's phone/location |
| Deferred | Phase 5.5 field checks, comprehensive concurrency/idempotency, moderation, import, history, advanced discovery and deployment |

**Estimate: Phase 6 95% overall; scoped source implementation 100%.** The remaining acceptance work is physical, not unfinished API/UI source. The estimate reserves completion credit for that acceptance and is not calculated from passing test counts.

## 20. Updated overall project completion estimate

Continue the historical audit's ten equally weighted workstreams; retain scores where no new physical/runtime evidence was added:

| Workstream | Score |
|---|---:|
| Android client foundation | 0.80 |
| Nerul mapping and discovery | 0.75 |
| Zero-cost local setup | 0.90 |
| Authentication/profile | 0.70 |
| Availability reporting | 0.45 |
| Community station mapping | 0.85 |
| Geospatial verification | 0.75 |
| Photographic evidence | 0.45 |
| Basic moderation | 0.00 |
| Free cloud deployment | 0.00 |
| **Total** | **5.65/10 = 56.5% → 57%** |

Increases from the historical 48% reflect community creation/catalog/duplicates, station provenance/unverified discovery, and separate tested contribution geography. No credit is added for unobserved phone behavior, moderation or deployment.

## 21. Phase 7 readiness

**Phase 7 development can begin** under the user's conditional progression policy: regression checks and real spatial/migration integration pass, and Phase 6's scoped implementation is available. Physical acceptance of Phase 5.5 and Phase 6 remains outstanding and must be recorded separately. This is not a release or field-verification sign-off. Phase 7 has not been started.
