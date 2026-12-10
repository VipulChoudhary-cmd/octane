# Phase 7 — Nearby station discovery, search and filters

Implemented and automatically checked **2026-12-10 (Asia/Calcutta)**. Scope: Android student project, Nerul, ₹0 services, local development. Earlier Phase 5, 5.5 and 6 reports remain historical records. Existing uncommitted Phase 6 changes were preserved. No commit was made. Phase 8 was not started.

## 1. Executive summary

The Nearby tab now provides public station discovery with debounced text search, multiple offered-fuel selections, fuel-correlated availability filtering, verification filtering, radius selection, nearest-first ordering, manual refresh and reusable station details. View on map carries the selected station into MapLibre, centers the camera, enlarges its marker and opens the existing sheet. Existing authenticated reporting and photographic evidence workflows remain in that sheet.

Scoped implementation is complete. **Phase 7 estimate: 95% including pending physical acceptance; overall project estimate: 59%.** These are workstream/acceptance estimates, not test coverage percentages. No new physical-device behavior was verified in this task.

## 2. Implemented functionality

- Public guest discovery, literal partial search by name/operator/address/city, and combined spatial/fuel/state/trust filters.
- Dynamic database fuel choices; ANY matching for multiple selections, with matching fuels prioritized on cards.
- UNKNOWN, FRESH, RECENT, AGING and STALE metadata kept separate from the last reported fuel state and station verification.
- Bounded results, deterministic PostGIS distances, empty/error/retry states, retained refresh results, coarse browsing fixes, explicit location retry/recenter, and no permission prompts on each search/filter request.
- Search debouncing, protection against obsolete success/error responses, coalesced refresh taps and post-contribution invalidation.
- Shared station identity and discovery data for map handoff, existing details/report/photo flows and selected-marker highlighting.

## 3. Architecture and design decisions

The existing FastAPI route, SQLAlchemy geography models, availability view, fuel catalog, Dio repository, Riverpod StateNotifier, LocationService, GoRouter shell and MapLibre annotations are reused. No service, package, second state framework, historical report loader or external geocoding/search system was added.

All station filters run in SQL before limiting results. One station query and one batch fuel/current-availability query are used; selected fuel IDs add one validation query. Empty station results avoid the second read. The existing geography GiST index remains usable because `ST_DWithin` receives the station geography column directly. Current report selection continues to use the existing view, which ranks the latest report per station/fuel. Discovery adds a defensive eligibility join for VERIFIED/POSSIBLE reports; a historical MISMATCH row cannot establish a reported state. Normal report writes already reject MISMATCH. The view, write algorithm, historical records and photo links are unchanged; there is no fallback or re-ranking of older reports.

## 4. Files created and modified

Created for Phase 7:

- `backend/app/services/station_discovery.py`
- `backend/tests/test_discovery.py`
- `backend/tests/conftest.py` (register/select the real PostGIS suite using its existing fixture dependencies)
- `mobile/lib/features/stations/discovery_filters.dart`
- `mobile/lib/features/stations/discovery_format.dart`
- `mobile/lib/features/stations/nearby_controller.dart`
- `mobile/lib/features/stations/nearby_screen.dart`
- `mobile/test/nearby_test.dart`
- `PHASE_7_IMPLEMENTATION.md`

Extended existing files:

- Backend station/catalog endpoints, station/catalog response schemas and `core/config.py`.
- Mobile station/catalog models, station repository, map controller/screen, router, Add screen and availability report sheet.
- `.env.example`, `README.md`, `PROJECT_CONTEXT.md`, `PROJECT_PROGRESS_AND_ROADMAP.md`.

The starting working tree already contained Phase 6 edits and untracked files, including its migration/report. They were retained and extended where needed. Phase 5/5.5/6 implementation reports were not rewritten.

## 5. API endpoint changes

`GET /api/v1/stations/nearby` remains public. Required coordinates, legacy `fuel_type_id`, existing station/fuel fields and default 5 km discovery requests remain supported. Additive fields include station `address`/`locality`, response `limit`, `has_more`, UTC `evaluated_at`, `freshness_policy`, `default_radius_m` and `max_radius_m`.

`GET /api/v1/fuel-types` remains public and database driven. It additionally returns `discovery_policy` with default/max radius and the existing freshness windows so the UI can honor server configuration before its first station request. Existing contribution policy/catalog fields remain intact.

All invalid parameters return the existing HTTP 422 `detail` response convention. Unknown/inactive fuel identifiers return 422 with a meaningful detail. Auth dependencies were not added to either public route. The protected creation/report/evidence routes retain their existing policies and thresholds.

## 6. Supported query parameters

| Parameter | Contract |
|---|---|
| `latitude`, `longitude` | Required finite coordinates, −90…90 and −180…180 |
| `radius_m` | Finite, >0, default `DEFAULT_SEARCH_RADIUS_M` (5000), maximum `MAX_SEARCH_RADIUS_M` (50000) |
| `q` | Optional text, at most 200 characters before trimming; blank means no text filter |
| `fuel_type_id` | Legacy optional active fuel UUID |
| `fuel_type_ids` | Repeated active UUID parameter, up to 100; unioned with the legacy selection; duplicate values are normalized |
| `availability_status` | Omit for all; AVAILABLE, UNAVAILABLE, LIMITED, UNKNOWN or STALE |
| `verification` | ALL (default), VERIFIED or UNVERIFIED |
| `sort` | `distance` only (default); other values rejected |
| `limit` | Integer 1…200, default 100; all filtering precedes the limit |

## 7. Example API requests and responses

Public examples from PowerShell (UUIDs below are existing catalog IDs):

```powershell
Invoke-RestMethod 'http://localhost:8000/api/v1/stations/nearby?latitude=19.033&longitude=73.016'
Invoke-RestMethod 'http://localhost:8000/api/v1/stations/nearby?latitude=19.033&longitude=73.016&radius_m=2000&q=nerul&verification=UNVERIFIED'
Invoke-RestMethod 'http://localhost:8000/api/v1/stations/nearby?latitude=19.033&longitude=73.016&fuel_type_ids=00000000-0000-0000-0000-000000000003&fuel_type_ids=00000000-0000-0000-0000-000000000002&availability_status=AVAILABLE&sort=distance&limit=100'
```

Illustrative abbreviated response; this is not a claim of a new real station or report:

```json
{
  "user_location": {"latitude": 19.033, "longitude": 73.016},
  "radius_m": 5000,
  "limit": 100,
  "has_more": false,
  "evaluated_at": "2026-12-10T10:00:00Z",
  "freshness_policy": {"fresh_minutes": 30, "recent_hours": 2, "stale_hours": 6},
  "default_radius_m": 5000,
  "max_radius_m": 50000,
  "stations": [{
    "id": "10000000-0000-0000-0000-000000000001",
    "name": "Example station", "brand": "Example operator",
    "address": "Sector example, Nerul", "locality": "Navi Mumbai",
    "latitude": 19.03305, "longitude": 73.01625, "distance_m": 27,
    "verification_status": "COMMUNITY_ADDED", "is_verified": false, "source": "COMMUNITY",
    "fuel_types": [{
      "id": "00000000-0000-0000-0000-000000000001",
      "name": "Petrol (Regular)", "category": "CONVENTIONAL",
      "availability_status": "UNKNOWN", "freshness": null, "reported_at": null
    }]
  }]
}
```

Malformed values return the standard validation response, for example HTTP 422 with `detail` describing the `sort` input when `sort=name` is supplied.

## 8. Search implementation

Trim leading/trailing whitespace and apply parameterized PostgreSQL `ILIKE` across station name, operator, address and city (the available locality field). Matching is case insensitive and partial. `%`, `_` and backslash are escaped as literal search text; quotes and SQL-looking input never become SQL syntax. Blank queries add no text predicate. No search index is justified for the small Nerul dataset. Stable distance/UUID ordering applies to all searches.

## 9. Fuel filtering semantics

Multiple selections mean **offers at least one selected fuel**. Only station-fuel relationships with `is_available_product=true` qualify. Selected identifiers must be active catalog rows. The response retains all offered fuels for existing details/report workflows; the Nearby card prioritizes and marks the selected matching products. Offering a fuel creates no availability inference. The catalog has a separate loading/retry state and no hardcoded Flutter fuel list.

## 10. Availability filtering semantics

- All: omit the parameter; preserve every reported state and UNKNOWN offering.
- AVAILABLE, UNAVAILABLE, LIMITED: at least one matching offered fuel has that last reported state **and FRESH metadata**. Labels in the UI explain the fresh cutoff.
- UNKNOWN: a matching offering has no eligible report, or its latest eligible state explicitly says UNKNOWN. Missing reports have null timestamps/freshness.
- STALE: a matching fuel has a report beyond the existing stale window; its underlying AVAILABLE/UNAVAILABLE/LIMITED/UNKNOWN state is retained.

The same correlated offering must satisfy fuel and availability predicates. Selecting CNG plus AVAILABLE cannot match available petrol at a station with unavailable CNG. An unverified station can have reports; a verified station can have UNKNOWN or old reports. These predicates are independent of station trust.

## 11. Freshness policy

The repository already had an authoritative policy, so the proposed new 60-minute heuristic was **not** substituted:

| Age at evaluation | Metadata |
|---|---|
| ≤30 minutes | FRESH |
| >30 minutes through 2 hours | RECENT |
| >2 hours through 6 hours | AGING |
| >6 hours | STALE |

These are provisional project heuristics, not validated real-time guarantees. Discovery calculates metadata and filter predicates from the same timezone-aware UTC request timestamp and settings. Inclusive boundaries are integration tested to a microsecond. Future timestamps preserve the last reported state/time, return null freshness and cannot satisfy a fresh-state filter; Flutter explains that freshness is unknown. Missing reports stay UNKNOWN. Aging never edits historical reports.

Nearby cards format relative ages against the returned evaluation timestamp, so they describe the request snapshot; manual refresh updates the snapshot and timestamps. The existing sheet also formats relative age using the returned policy. No background polling was added. FRESH/RECENT/AGING/STALE remain separate from state; cards say “Last reported …” and warn that availability is not guaranteed in real time.

Change `FRESHNESS_FRESH_MINUTES`, `FRESHNESS_RECENT_HOURS` and `FRESHNESS_STALE_HOURS` in backend configuration and restart the backend to change discovery windows. They must be positive and ordered. The catalog/nearby APIs expose them; no Flutter fuel/policy edit is needed. The legacy SQL view still contains its historical fixed windows for existing consumers; discovery computes configurable metadata from that view's timestamp without changing its report selection or schema. The real integration suite verifies an overridden 60-minute discovery cutoff.

## 12. Geographic scope and radius constraints

Default radius remains 5000 m; backend maximum remains 50000 m. Flutter offers 500 m, 1 km, 2 km, 5 km and 10 km where allowed by the returned policy, retaining a configured default/selected radius. Both catalog and response communicate server constraints. Radius configuration is independent of the approximate Nerul development rectangle: latitude 19.015–19.055, longitude 72.995–73.035. The same existing scope settings constrain discovery records. This is not an authoritative administrative boundary. No contribution boundary was expanded. A caller outside Nerul can receive a successful empty response.

## 13. Distance calculation and sorting

`ST_DWithin` and `ST_Distance` use WGS84 geography and metres. Results order by calculated distance then station UUID. Cards format 450 m / 1.2 km / 3.5 km. Controls explain straight-line distance. No routing, travel distance or ETA is implemented. Fetching limit+1 establishes `has_more`; Flutter asks users to narrow the radius/search if its 100-result cap is reached. No pagination system is necessary for the current four development stations.

## 14. Verification filtering

VERIFIED requires `is_verified=true` and existing status VERIFIED/OFFICIAL, matching Flutter's trust predicate. UNVERIFIED is its complement; ALL adds no predicate. Community creation still assigns COMMUNITY_ADDED and `is_verified=false`. Historical seed verification flags were preserved, not newly verified. Report geographic verification and fuel freshness remain distinct concepts.

## 15. Flutter Nearby screen implementation

The existing `/nearby` shell route now builds NearbyScreen. Riverpod retains its successful result, query, fuels, availability, trust and radius across tab navigation. Search uses a 350 ms debounce; a generation guard prevents an older success or error overwriting newer state. Repeated refresh taps share one request. Contribution invalidation waits for an older read to finish and then requests updated data.

The screen contains a radius/location header, refresh/recenter, clearable bounded search field, expandable mobile filter controls, clear-all action, straight-line sort explanation, station cards and pull-to-refresh. Cards show name/operator/address, distance, station trust, matching offered products, last reported state and relative age. Three fuels are shown without a selection; remaining products stay available in details.

Initial location, denied/permanently denied permission, disabled service, GPS timeout, station loading, empty geographic/filtered results, network/backend/unexpected errors and catalog failures have bounded/recoverable states. Previous results stay visible while refreshing or after refresh failure. Search/filter/ordinary refresh reuse the browsing fix; explicit recenter/retry reacquires GPS. Catalog failure does not prevent ordinary discovery after that bounded request fails. Catalog retry can recover configured radius policy. Contributions continue taking their own stricter GPS readings and enforcing ≤35 m accuracy and the unchanged effective-distance thresholds.

## 16. Map synchronization behavior

View on map writes the selected FuelStation to a shared provider and navigates through GoRouter. MapScreen adopts the same identity and discovery data, centers on the station, enlarges its circle to 14 px versus the usual 9 px and opens the existing details sheet after map/style initialization. No extra station lookup is needed for this handoff; even a station selected beyond the default map radius retains a marker. Nearby card selection opens that same sheet with evidence and Report availability actions, plus View on map.

Successful station creation and availability reporting publish a discovery revision. The current Nearby controller refreshes; the Add screen retains its previous map invalidation. Nearby filters persist. **Limitation:** this is selection/data synchronization, not a global filter controller. Map manual refresh uses the existing default nearby query; it does not edit or apply all Nearby filters. This avoids a disproportionate map refactor. Native camera movement, selected-marker appearance and lifecycle behavior require the Android checklist below.

## 17. Database changes and migrations

**No Phase 7 schema change, index or Alembic migration is required.** Existing station/address/city/verification fields, offered fuels, report timestamps, availability view and spatial indexes suffice. Revision remains **20261210_02**. Development data was never used as integration fixture data and no volume/database was reset.

Read-only development counts remain: 1 user, 4 stations, 9 fuel types, 12 offerings, 0 reports, 0 report items, 0 images. Phase 7 performs read-only discovery against development; synthetic contributions and timestamp scenarios use the existing separate `octane_phase6_test` database and clean up their own rows. All historical user/station/report/evidence relationships are preserved.

## 18. Automated test results

**60 new backend cases**, including **43 real PostgreSQL/PostGIS cases**, cover parameter validation, public/default compatibility, search fields/normalization/literal input, single/ANY fuel selection, all availability states, no-report and ineligible UNKNOWN, exact freshness boundaries/future timestamps, configurable cutoff, cross-fuel prevention, trust, combined filters, radius/scope, distance ties, limit placement, query counts, creation and report-to-discovery refresh. Fixtures use unique synthetic station/profile/report rows and the isolated database; no fake station was added to development.

**27 new Flutter tests** cover repository query encoding and public headers, distance/age formatting, missing/future/stale states, older success/error rejection, debounce/clear, repeated-refresh coalescing, reuse of coarse browsing GPS, post-contribution refresh ordering, disposal, server radius defaults, map identity adoption, guest list/loading/empty/error states, native-location error guidance, catalog retry, all controls, pull-to-refresh, details/report action and GoRouter map navigation. Native services are doubled; these tests do not establish physical operation.

## 19. Regression test results

| Check | Phase 6 baseline | Phase 7 result | Failed / skipped / deselected |
|---|---:|---:|---|
| Complete backend suite | 130 passed | **190 passed** | 0 / 0 / 0 |
| Real PostgreSQL/PostGIS subset, also included above | 46 passed | **89 passed** | 0 / 0 / 101 |
| Complete Flutter suite | 34 passed | **61 passed** | 0 / 0 / 0 |
| Flutter analysis | Zero issues | **Zero errors, warnings or info** | — |
| Flutter dependencies | Passed | **Passed**, existing locked versions | — |

Exact regression commands from `D:\octane`:

```powershell
docker compose exec -T backend env TEST_DATABASE_URL=postgresql+asyncpg://postgres:postgres@db:5432/octane_phase6_test pytest -q -p no:cacheprovider --tb=short
docker compose exec -T backend env TEST_DATABASE_URL=postgresql+asyncpg://postgres:postgres@db:5432/octane_phase6_test pytest -q -p no:cacheprovider --tb=short -m postgis
```

Full backend result: 190 passed in 9.42 s. Selected integration result: 89 passed, 101 deselected in 6.61 s. The `postgis` marker selects existing DB fixtures plus the image round trip; counts do not double-count those tests as additional full-suite cases. One existing Starlette/httpx deprecation warning remains per run. All old tests remain; none was weakened or removed.

From `D:\octane\mobile`:

```powershell
flutter pub get
flutter analyze --no-pub
flutter test --no-pub --reporter expanded
flutter build apk --debug --no-pub --dart-define-from-file=../.local/mobile-defines.json
```

Dependency resolution passed; 101 newer incompatible package notices did not upgrade dependencies. Complete Flutter tests passed (61); full static analysis reported no issues. Targeted development checks also ran the original 130-test backend suite, `pytest ... tests/test_discovery.py` (59 before the configurable-policy case was added), the original 34 Flutter tests and `flutter test --no-pub --reporter expanded test/nearby_test.dart` (25 before two asynchronous lifecycle cases were added). Dart formatting was applied only to touched/new source and the new test. Those earlier counts are intermediate, not current totals.

Resolved development failures: initial import/style lint notices, test timing before an ExpansionTile animation completed, and a test expecting the trust label without its existing explanatory text. The real widget hit tests now pass without suppressed warnings. Docker named-pipe access initially required approval. A sandboxed Flutter analyze command stalled with no output, was interrupted and rerun with approved SDK access. No remaining implementation blocker is known.

Final source/whitespace checks also passed from the repository root:

```powershell
docker compose exec -T backend python -m compileall -q app tests
git -c safe.directory=D:/octane diff --check
```

Read-only live HTTP smoke checks inside the running backend passed: `/health` healthy, `/fuel-types` 9 active products with the discovery policy, default nearby 4 stations, and `q=nerul&availability_status=UNKNOWN&sort=distance` 4 stations. The command executed was:

```powershell
docker compose exec -T backend python -c "import urllib.request,json; base='http://localhost:8000'; health=json.load(urllib.request.urlopen(base+'/health')); catalog=json.load(urllib.request.urlopen(base+'/api/v1/fuel-types')); nearby=json.load(urllib.request.urlopen(base+'/api/v1/stations/nearby?latitude=19.033&longitude=73.016')); filtered=json.load(urllib.request.urlopen(base+'/api/v1/stations/nearby?latitude=19.033&longitude=73.016&q=nerul&availability_status=UNKNOWN&sort=distance')); assert health['status']=='healthy'; assert len(nearby['stations'])==4; assert catalog['discovery_policy']['default_radius_m']==5000; assert nearby['freshness_policy']['fresh_minutes']==30; assert filtered['stations']; print('Public HTTP smoke passed: healthy, catalog='+str(len(catalog['fuel_types']))+', nearby='+str(len(nearby['stations']))+', combined-search-unknown='+str(len(filtered['stations'])))"
```

Git emitted only existing LF/CRLF normalization notices. Development revision/count checks before and after testing matched §17; all API smoke requests were reads. No environment configuration change is required: `.env.example` now documents the existing radius ceiling and freshness semantics, and existing local `.env`/mobile defines remain unchanged.

## 20. Android build results

**PASSED.** `assembleDebug` completed in **45.9 s**; artifact `mobile/build/app/outputs/flutter-apk/app-debug.apk`, **227,601,393 bytes**. The Java native-access warning is nonfatal and was also present in Phase 6. This is a debug APK, not a release-signed/store build. It was not installed or physically tested in this task.

The existing ignored public mobile define file was reused. No secret or private configuration was printed or changed. This APK is for local debug development; native acceptance was not inferred from compilation.

## 21. Known limitations

- Freshness describes the last report and a request snapshot, not guaranteed current stock; manual refresh updates discovery. Existing SQL-view fixed windows for other consumers are retained.
- Map selection/data synchronize; full global map/Nearby filter sharing is deferred. Native GPS/map/camera/device behavior remains unobserved here.
- Approximate Nerul rectangle and historical seed flags retain their earlier limitations; no authoritative boundary, OSM import or station verification exercise was added.
- The bounded list has no page navigation. Users narrow filters if more than 100 results match.
- API, map styles/tiles and Supabase require their existing reachable local/free services. No cloud deployment was attempted.
- Existing report/station concurrency and idempotency issues, in-memory photo retry, moderation and durable offline queues remain deferred. No unrelated hardening or Phase 8 details/history redesign was undertaken.

## 22. Remaining physical-device acceptance checklist

All items below are **NOT RUN / pending user acceptance**. Record device/Android version and PASS/FAIL/BLOCKED evidence; do not replace them with widget/PostGIS results.

1. With the local API reachable from the Android phone, launch as guest at Nerul. Confirm Nearby list, actual location, nearest-first straight-line distances and MapLibre streets/markers. At home outside the pilot radius, confirm the informative empty state.
2. Search a real listed name, partial operator and locality with mixed case/outer spaces; type rapidly, clear search and check that results follow the latest input. Search a nonexistent phrase and recover with Clear filters.
3. Select one and several offered fuels; check ANY matching and selected products on cards. Combine CNG with Available and confirm petrol availability alone cannot satisfy it. Inspect Unknown and Stale; do not create fabricated reports to populate a state.
4. Check verified/unverified filters, all allowed radii, distance ordering, Clear all and retained filters after switching tabs. Verify old availability is labeled last reported/aging/stale with sensible relative ages.
5. Pull to refresh and use toolbar refresh/recenter. Disable the API/network, verify errors and previous-result retention, then restore/retry. Exercise permission denial/permanent denial, Location off and recovery; no repeated permission prompts on text/filter changes.
6. Open a card: inspect existing fuels, photo evidence and reporting action. View on map: confirm same station, camera center, enlarged selected marker and sheet. Check pan/zoom, back/tab navigation, background/resume and map style recreation.
7. Log out and confirm public Nearby/map/evidence still work; protected report/Add actions request login. Recheck saved session, confirmation callback and actual token refresh after expiry from Phase 5.5.
8. At a real unmapped station inside the contribution boundary, complete Phase 6 precise-GPS/duplicate-review creation with accurate offered fuels. Confirm unverified status, UNKNOWN initial availability, discovery after refresh/restart and guest visibility. Do not create fake stations.
9. At a listed station with actual GPS accuracy ≤35 m, submit an accurate offered-fuel report once. Confirm Nearby refresh, changed last reported state/time, map details and unchanged VERIFIED/POSSIBLE effective-distance rules. Check the five-minute duplicate guard and poor-GPS/distant-report rejection.
10. Complete Phase 5.5 camera/gallery, ownership and failed-photo retry checks; confirm retry uploads only the photo. Check account change/logout handling without replaying contributions. Arrange laptop/phone network reachability for field testing before travel.

## 23. Deferred Phase 5.5 and Phase 6 checks

Their physical acceptance remains pending: field GPS accuracy, station report/current-state update, camera/gallery/evidence upload/retry and ownership, duplicate rejection, permission/settings recovery, logout/guest, email callback and token refresh; plus native Add map selection/recenter, real community creation/duplicate review and persistent unverified discovery. Earlier user-reported login/profile/session restoration and earlier APK install remain historical evidence only. This task adds no phone install or field-test claim. The latest user instruction conditionally authorized Phase 7 despite those gaps.

## 24. Phase 7 completion estimate

**100% scoped source implementation; 95% phase completion including acceptance.** The phase estimate reserves 5 percentage points for the outstanding physical checklist. Automatic and real DB integration checks are complete. The estimate is an engineering assessment of delivered scope and missing acceptance, not a fraction of passing tests. Failed device acceptance may require fixes before the phase can be called complete.

## 25. Updated overall completion estimate

Continue Phase 6's ten equally weighted workstreams. Only mapping/discovery increases, from 0.75 to 0.95, for the implemented and integrated public discovery workflow. Other scores remain unchanged because this task did not establish new field, Auth, photo, moderation or deployment evidence.

| Workstream | Score |
|---|---:|
| Android client foundation | 0.80 |
| Nerul mapping and discovery | 0.95 |
| Zero-cost local setup | 0.90 |
| Authentication/profile | 0.70 |
| Availability reporting | 0.45 |
| Community station mapping | 0.85 |
| Geospatial verification | 0.75 |
| Photographic evidence | 0.45 |
| Basic moderation | 0.00 |
| Free cloud deployment | 0.00 |
| **Total** | **5.85/10 = 58.5% → 59%** |

The previous Phase 6 estimate was 5.65/10 = 56.5% → 57%; it remains recorded in that report. Additional passing tests support confidence but do not themselves increase workstream scores.

## 26. Phase 8 readiness

**Engineering prerequisites for Phase 8 are available:** scoped discovery is implemented, complete regressions and real PostGIS cases pass, and the debug build is checked as recorded above. Phase 8 can be authorized under the same conditional progression approach while physical acceptance remains separately pending. This is not a release/field sign-off. No Phase 8 work was started; this task stops after Phase 7 implementation, regression checks and documentation.
