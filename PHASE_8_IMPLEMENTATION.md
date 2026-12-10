# Phase 8 — Station details, availability history and user contributions

Implemented and verified **2026-12-10 (Asia/Calcutta)** in `D:\octane`. Android only, Nerul/Navi Mumbai, existing local infrastructure and ₹0 services. The user's Phase 8 request conditionally authorizes this work while physical acceptance of Phases 5.5–7 remains pending. No Phase 9 work or commit was performed.

## 1. Executive summary

Phase 8 adds public station details, paginated availability history, a photographic gallery with a full-screen zoom viewer, and an authenticated contribution dashboard with personal report/station/photo histories. The existing report form, image upload/storage, Supabase authentication, availability view, freshness settings and selected-station map handoff are reused.

**Current checks: 234 backend tests pass, including 125 real PostgreSQL/PostGIS cases; 93 Flutter tests pass; Flutter analysis reports zero issues; dependencies resolve; the Android debug APK builds; 22 read-only live HTTP checks pass.** The PostGIS cases are a subset of the 234, not additional tests. Device acceptance is still pending.

No migration, dependency, credential or environment configuration change is required. Development revision remains `20261210_02`; existing records and relationships are preserved. Source implementation is complete; the phase estimate including outstanding physical acceptance is **95%**. Overall project estimate is **65%** under the existing ten-workstream method (§30).

## 2. Implemented functionality

- Guest station information with every offered fuel, last reported state, server freshness policy, report/evidence counts, source and explicit station verification.
- Public newest-first report history, fuel filtering, matching-item identification, bounded pagination, evidence counts and report-location verification.
- Public evidence preview and paged gallery, upload/report timestamps, all associated fuel items, loading/error/retry, full-screen viewing and pinch-to-zoom.
- JWT-owned contribution statistics and paginated personal reports, stations and evidence.
- Profile statistic cards, contribution-history actions, refresh and existing identity/name/logout controls.
- Map preview/Nearby/history → dedicated details; details/contributed stations → existing map selection; histories/gallery → full-screen photograph.
- Contribution-triggered refresh using the existing revision counter, account-specific history state and rejection of obsolete responses.

No editing, deletion, reputation, import, moderation, cloud infrastructure, durable queue or new contribution validation was introduced.

## 3. Architecture and design decisions

Read schemas explicitly allowlist response fields. `contribution_history.py` contains small batch-read helpers; it is not a new repository layer or a generic pagination framework. The existing Nearby fuel query was extracted into `station_fuels` and is used by Nearby, Details and contributed-station history. Its view, eligibility join, ordering and configurable freshness expression remain unchanged.

Reports and evidence are selected in bounded SQL pages before their fuel items are batch-loaded. Station names are joined in the page query, counts use database aggregates, and no per-result ORM relationship loads are needed. For the small Nerul dataset, existing spatial, report station/time, user and association indexes suffice. No new index is justified at current scale.

The Flutter client keeps Riverpod, Dio and GoRouter. `HistoryController` implements only refresh, bounded page append, duplicate suppression and generation checks. Public and private screens share display components; personal query keys include the expected account identity. Existing API authentication obtains the current verified session token rather than sending a contributor ID.

## 4. Files created and modified

Created:

- `backend/app/api/v1/endpoints/history.py`
- `backend/app/schemas/history.py`
- `backend/app/services/contribution_history.py`
- `backend/tests/test_history.py`
- `backend/tests/phase8_live_smoke.py`
- `mobile/lib/features/stations/history.dart`
- `mobile/lib/features/stations/station_details_screen.dart`
- `mobile/lib/features/stations/evidence_gallery.dart`
- `mobile/lib/features/profile/contribution_history_screen.dart`
- `mobile/test/history_test.dart`
- This report.

Modified for Phase 8:

- Backend `api/v1/router.py`, `endpoints/stations.py`, `endpoints/images.py`, `endpoints/profile.py`, and `tests/test_image_endpoints.py`.
- Mobile station model/repository, Nearby screen, report sheet, map screen, Profile screen, router and `test/nearby_test.dart`.
- `PROJECT_CONTEXT.md`, `PROJECT_PROGRESS_AND_ROADMAP.md`, `README.md`.

The checkout already contained substantial modified/untracked Phase 6/7 work. It was retained. Git's complete diff therefore includes earlier phases; it is not a Phase 8-only change list. Existing historical implementation reports were preserved. No commit, reset, worktree replacement or dependency upgrade was made.

## 5. Station details API

`GET /api/v1/stations/{station_id}` is public. UUID validation returns 422 for malformed identifiers; nonexistent or outside-pilot stations return 404. The same configurable geographic rectangle used by discovery applies. It is an approximate development area, not an authoritative administrative boundary.

Response fields include `id`, `name`, `brand`, `address`, `locality`, coordinates, `source`, `verification_status`, `is_verified`, creation/update timestamps, complete `fuel_types`, `evaluated_at`, `freshness_policy`, `report_count` and `evidence_count`. Counts include publicly eligible contributions only. No historical collection is embedded.

`distance_m` is null because a public details request requires no user location. Flutter displays the discovery-supplied straight-line distance when details were opened with that preview. Missing distance is hidden, including in the map preview, rather than displayed as zero metres away. No location permission is requested to read details.

## 6. Public availability history API

`GET /api/v1/stations/{station_id}/reports?fuel_type_id={uuid}&limit=20&offset=0`

The response is `{items, limit, offset, has_more}`. A report contains its UUID, station ID/name, UTC `reported_at`, report `verification_status`, complete `items` and evidence count. Each fuel item has `fuel_type_id`, `fuel_name`, `availability_status` and `matches_filter`.

Filtering selects reports containing the requested fuel. It retains their complete fuel-item relationship and marks the matching item, avoiding the implication that every item matched. Malformed/unknown fuel UUIDs return 422. A known fuel without reports produces an empty page. Historical inactive catalog IDs may still be inspected; history is not limited to today's active contribution catalog.

Only VERIFIED/POSSIBLE reports are public. MISMATCH and any other ineligible status are excluded before pagination. Empty history returns 200 with an empty list. Station validation is the same as Details. No contributor identity, notes or precise reporter location is exposed.

## 7. Evidence gallery implementation

`GET /api/v1/stations/{station_id}/evidence?limit=20&offset=0` provides the paged metadata envelope. Each image appears once, with station/report IDs and name, upload/report timestamps, geographic verification, all fuel items and the existing `/api/v1/images/{image_id}` reference.

The legacy station `/images` endpoint keeps its list shape and single-fuel metadata fields. It now accepts bounded limit/offset and selects one deterministic representative fuel per image; it no longer duplicates a photograph for multi-fuel reports. The report image list is bounded as well. New gallery consumers use `/evidence` for all fuel items and `has_more`.

Public lists and byte reads enforce eligible linked reports and in-scope stations. Orphaned/ineligible evidence is not public. Byte responses use `public, no-cache` so subsequent reads revalidate visibility. Previously retrieved public bytes cannot be recalled from a client. Upload ownership, sanitization, format/size checks, EXIF removal and local storage are unchanged.

The client initially retrieves three metadata records on Details and twenty in the gallery. Visible list children load images lazily; previews decode at bounded width. Full-resolution decoding occurs in the full-screen `InteractiveViewer`. The byte route still supplies the sanitized original, so this is not a separate thumbnail service. Loading indicators, broken-image text, eviction/retry and informative empty states are included. An account-owned viewer hides its metadata/image after logout or account change; public viewers remain available to guests.

## 8. Authenticated profile and statistics API

Existing `GET/PATCH /api/v1/users/me` and display-name behavior are retained. Profile GET now explicitly uses `Cache-Control: private, no-store` and `Vary: Authorization`.

`GET /api/v1/users/me/stats` returns:

```json
{"reports": 1, "stations": 1, "evidence": 1}
```

Three scalar aggregate subqueries count reports, stations with `created_by=user.id`, and successfully persisted image records. Report items are never counted as separate reports. Failed/incomplete uploads leave no successful image record and do not increase the count. Empty accounts return zeros. Existing denormalized profile counters/roles are not rewritten. Counts describe all of the owner's submissions, not only publicly eligible reports.

## 9. Personal contribution history APIs

All require the existing verified JWT and local profile provisioning:

| Endpoint under `/api/v1` | Contents and ownership |
|---|---|
| `GET /users/me/reports` | Report station/name, time, geographic status, all fuel items, evidence count; `Report.user_id` |
| `GET /users/me/stations` | Station identity/operator/address/locality, creation time, current verification, coordinates and offered fuels; `Station.created_by` |
| `GET /users/me/evidence` | Successfully persisted linked image metadata, station/report details and existing image reference; `Image.user_id` |

Ownership filters precede pagination. The endpoints do not accept a target contributor identity. There is no public user-history route. All use the bounded page envelope and explicit private/no-store headers. Personal reports retain their recorded status, including an ineligible historical record, without promoting it to public evidence. Public byte visibility remains independent of private metadata ownership. An ineligible historical image can therefore remain in its owner's metadata history while its public image URL returns 404. Orphaned images without an associated report/station are excluded from linked history; successful-record statistics can still count such old records.

## 10. Example API requests and responses

These are illustrative contract examples, not records inserted into development. IDs are placeholders to replace with actual returned UUIDs.

```http
GET /api/v1/stations/10000000-0000-0000-0000-000000000001
GET /api/v1/stations/10000000-0000-0000-0000-000000000001/reports?fuel_type_id=00000000-0000-0000-0000-000000000001&limit=5&offset=0
GET /api/v1/stations/10000000-0000-0000-0000-000000000001/evidence?limit=20&offset=0
GET /api/v1/users/me/stats
Authorization: Bearer <current-user-access-token>

GET /api/v1/users/me/reports?limit=20&offset=0
Authorization: Bearer <current-user-access-token>

GET /api/v1/users/me/stations?limit=20&offset=0
Authorization: Bearer <current-user-access-token>

GET /api/v1/users/me/evidence?limit=20&offset=0
Authorization: Bearer <current-user-access-token>
```

Details response excerpt (additional station metadata is described in §5):

```json
{
  "id": "10000000-0000-0000-0000-000000000001",
  "name": "Example Nerul station",
  "source": "COMMUNITY",
  "is_verified": false,
  "verification_status": "COMMUNITY_ADDED",
  "distance_m": null,
  "evaluated_at": "2026-12-10T12:00:00Z",
  "freshness_policy": {"fresh_minutes": 30, "recent_hours": 2, "stale_hours": 6},
  "report_count": 1,
  "evidence_count": 0,
  "fuel_types": [{
    "id": "00000000-0000-0000-0000-000000000001",
    "name": "Petrol", "category": "CONVENTIONAL",
    "availability_status": "LIMITED", "freshness": "STALE",
    "reported_at": "2026-12-10T04:00:00Z"
  }]
}
```

Public or personal report-page example:

```json
{
  "items": [{
    "id": "20000000-0000-0000-0000-000000000001",
    "station_id": "10000000-0000-0000-0000-000000000001",
    "station_name": "Example Nerul station",
    "reported_at": "2026-12-10T04:00:00Z",
    "verification_status": "POSSIBLE",
    "items": [{
      "fuel_type_id": "00000000-0000-0000-0000-000000000001",
      "fuel_name": "Petrol", "availability_status": "LIMITED", "matches_filter": true
    }],
    "evidence_count": 0
  }],
  "limit": 5, "offset": 0, "has_more": false
}
```

Empty history/gallery: `{"items":[],"limit":20,"offset":0,"has_more":false}`. Unauthenticated private access returns 401. Current development has no reports/images, so its live history checks appropriately exercise empty public pages; populated flows use isolated integration fixtures.

## 11. Pagination semantics

Default limit **20**, allowed **1–100**; offset **0–100000**, integer only. Queries request `limit+1` rows to determine `has_more`, return at most limit, and do not calculate unneeded historical total counts. Public/owner filters run before SQL offset/limit.

Reports order by `(reported_at DESC, id DESC)`, stations by `(created_at DESC, id DESC)`, and new gallery evidence by `(uploaded_at DESC, id DESC)`. Equal timestamps therefore have deterministic ordering. Legacy image lists preserve report-time ordering with image-ID tie-breaking.

Next offset is the number of raw records already consumed. The Flutter controller blocks repeated pagination while a request is in flight, retains successful pages on pagination failure, retries the same offset, and suppresses repeated IDs. Refresh starts at offset zero.

Offset pagination is not a snapshot: new contributions between pages can shift positions, repeat or skip records. The client removes repeated IDs; refresh obtains a new ordered list. There is no concurrent-insert snapshot guarantee. This deliberate limitation fits the limited dataset without introducing cursors or infrastructure.

## 12. Availability freshness consistency

The unchanged current-availability view chooses the latest report per station/fuel. The existing eligibility join accepts only VERIFIED/POSSIBLE view rows. In particular, if the view's latest historical row is ineligible, no competing algorithm falls back to an older report; the offered fuel remains UNKNOWN, as in Phase 7.

The shared SQL freshness expression uses aware UTC evaluation time and existing settings:

| Freshness | Age |
|---|---|
| FRESH | Up to and including 30 minutes |
| RECENT | Greater than 30 minutes, through 2 hours |
| AGING | Greater than 2 hours, through 6 hours |
| STALE | Greater than 6 hours |

Missing/future timestamps cannot establish freshness. Reported state and age remain separate; stale LIMITED/AVAILABLE reports retain their state and are labeled last reported, not guaranteed stock. History is never rewritten as it ages. Flutter reuses Phase 7 formatting with the returned policy/evaluation time; it introduces no new cutoff policy. The legacy image freshness helper also treats future time as UNKNOWN. Station verification and geographic report verification have separate labels.

## 13. Public/private response boundaries

Public reads expose station coordinates, station trust/source, availability items, timestamps, report geographic status, evidence counts and sanitized image references. They omit contributor emails/subjects/local IDs, private profile metadata, notes, precise reporter/capture GPS, authentication data and storage paths.

Personal histories expose only the current owner's linked contribution information, with the same safe metadata fields. Own profile email/display name remain in the authenticated profile endpoint. No service-role key, backend JWT secret, filesystem path or token is embedded in Flutter or documentation. Public evidence is deliberately public; no new storage provider or private-photo product is implied.

## 14. Authentication and ownership enforcement

All private routes depend on `get_current_user`, preserving signature, expiry, issuer, audience, authenticated-role checks and existing local provisioning. No client identity parameter establishes ownership. Synthetic JWT integration tests exercise two independent accounts, invalid/expired tokens and empty accounts. Existing photo upload/owner-only retry checks continue to pass.

Private history families are keyed by account, query and page size and auto-dispose when unused. Logout/account changes rebuild private screens as guest/new-account state, dispose old subscriptions and hide account-owned full-screen viewers. Controller generations reject obsolete pages; Riverpod discards obsolete profile/statistic requests. The existing API client rejects late 401s only for the corresponding current token and never replays writes. Widget tests explicitly complete account A's old requests after account B's data.

## 15. Flutter Station Details screen

`/stations/:stationId` displays station identity/address/source/trust, optional discovery distance, all offered fuels, explicit Unknown/Limited labels, relative report age and server freshness. The screen has initial loading, not-found/network errors, retry, toolbar refresh and pull-to-refresh. Refresh failures are rendered by providers without escaping the callback as unhandled errors.

Details fetches station metadata, five recent reports and three evidence metadata records independently. It keeps the history subscriptions while refreshing metadata, avoiding duplicate reload requests. Fuel selection resets history to its first page; Load more appends bounded reports. Photos on reports with evidence open the station gallery. The existing authenticated report sheet is launched, with the existing guest login-and-resume behavior. No second reporting implementation was created.

## 16. Flutter Profile improvements

Guests retain login/register and the existing public tab navigation. Authenticated users retain display-name editing, email, session feedback and logout, with statistic cards and actions for all three histories. Statistics have loading, zero, failure/retry and refresh states. The existing Supabase session stream covers restored sessions, expiry and logout; current-account providers reload on identity changes. Session restoration is not inferred from test doubles as physical acceptance.

## 17. Contribution history screens

`/profile/reports`, `/profile/stations` and `/profile/evidence` use the same simple bounded list/controller. Guests see a login prompt and trigger no personal-history request. Lists have loading, pull-to-refresh, empty/error/retry, deterministic pagination and duplicate suppression.

Report cards show station, fuel states, date, report-location verification and evidence count, and open Details. Station cards show operator/address/date/current trust, open Details and offer View on map. Evidence cards show preview/upload/report metadata and open the full-screen viewer. An unverified community station stays explicitly unverified in its owner's history.

## 18. Navigation and map integration

The existing map marker bottom sheet remains a lightweight working preview. Open station details launches the dedicated route. Nearby cards retain their working preview/report actions and add a direct Open station details action. Report/station histories open the associated station; the complete gallery is `/stations/:stationId/gallery`.

Details and contributed stations set the existing `selectedMapStationProvider` and navigate to `/map`. MapLibre selection/camera/highlighting reuse Phase 7's handoff; no second map controller exists. GoRouter back navigation preserves the Nearby query/controller where practical; this is covered by a navigation test. Bottom navigation remains present for the new routed screens. Full-screen photos use the existing Navigator in the shell, with a normal back action. Full global Map/Nearby filter synchronization remains deferred.

## 19. Refresh and invalidation behavior

The existing `discoveryRevisionProvider` remains the shared contribution signal. Report acceptance already increments it; Details/history/statistics now subscribe. Station creation retains its signal and map invalidation, refreshing personal station history/statistics too. Successful photo upload, including the existing map-preview retry, additionally signals a revision so gallery/counts/personal evidence update.

Map refresh/report responses, geographic validation, duplicate protection and report-first photo retry remain intact. If a photo fails, the report remains submitted and existing in-memory retry behavior remains available in the report sheet/map preview. Durable retries are not added. Refresh/generation handling prevents stale page results from replacing newer ones; there is no polling or WebSocket.

## 20. Database changes and migrations

**No Phase 8 schema change, index or Alembic migration is required.** Revision remains **`20261210_02`**. No migration was applied and no migration backup was necessary. No development row, volume, SQL view, threshold or ownership relationship was reset/rewritten.

Read-only snapshots before and after the final backend regressions matched full-row SHA-256 fingerprints for all seven business tables. Counts: **1 user, 4 stations, 9 fuels, 12 offerings, 0 reports, 0 report items, 0 images**. These also match the Phase 7 documented counts. The fingerprint comparison covers the final regression window, not a claimed pre-edit backup. Integration fixtures use only the existing isolated `octane_phase6_test` database and temporary photo storage and remove their own rows.

## 21. Automated test results

The historical Phase 7 baseline remains 190 backend / 89 PostGIS / 61 Flutter. Phase 8 adds **44 backend cases** and **32 Flutter cases** (31 in `history_test.dart`, one Nearby navigation case).

New backend coverage includes public Details, invalid/missing/outside-scope stations, complete fuels/UNKNOWN, current-state consistency, exact freshness boundaries/future times, report ties/filtering/pagination, private-field exclusion, multi-fuel image deduplication, eligible public lists/bytes, own statistics without item double-counting, all three ownership histories, other-account emptiness, invalid/expired/missing JWTs, query counts and actual report/photo contribution round trips.

Flutter coverage includes public/owned request encoding, loading/error/retry, all Details fuels/Unknown/stale, bounded report preview/filter/more, empty history/gallery, guest login, map preview/details/map navigation, retained Nearby search on back, revision refresh without duplicate requests, personal histories/statistics, profile failures, refresh failure recovery, pagination coalescing/retry, obsolete refresh/disposal, account changes/logout and old-account responses, actual decoded image doubles, broken images/retry and full-screen account isolation. Existing native/GPS/report/photo tests remain.

Image success tests precache a valid generated PNG using a stable provider and assert no broken-image state. They exercise decoding and widgets, not Android camera/network performance. Existing image fake-DB tests were adapted to recognize the additional public scope/visibility query; no assertion was weakened or removed.

## 22. Real PostgreSQL/PostGIS integration results

**125 passed, 0 failed, 0 skipped, 109 deselected** in **10.45 s**. This is the explicitly selected database subset of the 234-case backend suite. It includes **36 new Phase 8 database cases**. The other eight new cases reject unauthenticated/invalid requests without a database fixture.

Fixtures use synthetic JWT identities, real PostGIS geography, relational rows, uploads normalized into temporary storage and actual ASGI API calls. They establish tested server/database rules, not live Supabase-issued refresh/callback or physical Android operation.

Fixed-round-trip assertions: Details uses three SQL queries; nonempty public report/evidence pages use three each; fuel validation adds one when filtering reports. Query counts do not grow with page length. Existing Nearby query-count regressions still pass.

## 23. Regression test results and exact commands

| Check | Historical Phase 7 | Current Phase 8 | Failed / skipped / deselected |
|---|---:|---:|---|
| Complete backend | 190 | **234 passed**, 12.06 s | 0 / 0 / 0 |
| Real PostGIS subset included above | 89 | **125 passed**, 10.45 s | 0 / 0 / 109 |
| Complete Flutter | 61 | **93 passed** | 0 / 0 / 0 |
| Flutter analysis | Zero issues | **Zero errors, warnings and info** | — |
| Flutter dependency resolution | Passed | **Passed**, existing locked constraints | — |

From `D:\octane`:

```powershell
docker compose ps
docker compose up -d
docker compose exec -T backend env TEST_DATABASE_URL=postgresql+asyncpg://postgres:postgres@db:5432/octane_phase6_test pytest -q -p no:cacheprovider --tb=short
docker compose exec -T backend env TEST_DATABASE_URL=postgresql+asyncpg://postgres:postgres@db:5432/octane_phase6_test pytest -q -p no:cacheprovider --tb=short -m postgis
docker compose exec -T backend python -m compileall -q app tests
docker compose exec -T backend python -m tests.phase8_live_smoke
git -c safe.directory=D:/octane diff --check
```

From `D:\octane\mobile`:

```powershell
flutter pub get
flutter analyze --no-pub
flutter test --no-pub --reporter expanded
flutter build apk --debug --no-pub --dart-define-from-file=../.local/mobile-defines.json
```

Development iterations additionally ran `pytest -q -p no:cacheprovider --tb=short tests/test_image_endpoints.py`, `pytest -q -p no:cacheprovider --tb=short tests/test_history.py` inside the backend with the same `TEST_DATABASE_URL`, and `flutter test --no-pub --reporter expanded test/history_test.dart`. Dart format was applied to touched/new Dart files. Intermediate backend totals included 190/232 and Flutter 23/29/91 while tests were added; these are not the final totals.

Resolved development failures: an extracted helper initially collided with a local variable name; legacy fake queries needed to distinguish station scope from upload GPS reads; the Details refresh initially disposed/recreated history subscriptions; test scroll direction/lint notices were corrected; image success fixtures initially recreated provider bytes and contained an invalid PNG, now replaced by a stable, valid, decoded fixture. Initial-image loading indicators and refresh-failure tests remain enabled. No failing check is waived.

Docker named-pipe access and SDK-cache access required the tool's approved execution mode. The first sandboxed SDK command stalled, was interrupted and rerun with approved access. Git's existing ownership mismatch was handled per command with `-c safe.directory=D:/octane`, not a global config edit. One existing Starlette/httpx deprecation warning remains in backend runs; dependency resolution notes 101 newer incompatible versions without upgrades. Existing Gradle native-access warnings are nonfatal. No remaining environment blocker is known.

## 24. Android build results

The final debug build passes using the existing ignored public mobile define file. `assembleDebug` completed in **11.8 s**; artifact `mobile/build/app/outputs/flutter-apk/app-debug.apk`, **227,630,194 bytes**. This is a local debug APK, not a release-signed artifact; no install or physical test was performed during Phase 8.

## 25. Live API smoke test results

`python -m tests.phase8_live_smoke` runs inside the existing backend and passed **22 read-only checks**: healthy PostgreSQL/PostGIS readiness, active catalog, four discovered stations, each station's Details/Nearby fuel/policy consistency, bounded report/evidence pages and compatible legacy images list, plus unauthenticated rejection from all four new private routes. It reported **9 active fuels** and **4 stations**. It also printed only table counts/fingerprints and revision, without profile contents or secrets.

These checks do not insert fictional stations or inaccurate reports into development. Authenticated populated flows and image round trips are verified against the isolated test DB; live smoke does not claim a real user's JWT was exercised.

## 26. Known limitations and deliberate scope choices

- Physical phone/GPS/MapLibre/camera/session acceptance remains pending. Building and widget doubles are separate evidence.
- Offset pages can shift under concurrent insertions; refresh and client duplicate suppression are sufficient for this phase, not snapshot isolation.
- Gallery previews download the existing sanitized image bytes; no separate server thumbnail pipeline or storage provider is added. Images load lazily within bounded pages.
- Personal ineligible/orphaned historical evidence has the visibility limitations described in §9. Existing successful-record statistics are truthful counts, not a moderation/reputation score.
- Pending photo retries remain one account-scoped in-memory item; restart persistence, broad write idempotency and concurrent duplicate races remain Phase 10 work.
- The approximate pilot rectangle, historical seed verification flags and separate Map/Nearby filters retain their Phase 7 limitations. No automatic station verification, editing/deletion, OSM import, moderation or deployment was implemented.

## 27. Remaining physical-device tests — combined Android checklist

**All checks below are NOT RUN / pending in Phase 8.** Record device/Android version and observed PASS/FAIL/BLOCKED results. Use actual stations and accurate reports; do not fabricate contributions to populate empty states. Empty views are valid acceptance cases.

1. As guest, open a Map marker/preview → Open station details; check back/tab behavior and native map rendering.
2. Open Nearby → dedicated details; return and confirm retained search, fuel/trust/radius filters and straight-line distance display.
3. Inspect every supported fuel, Unknown/no-report, Limited where real data exists, relative age and Fresh/Recent/Aging/Stale labels. Confirm stale stock is only last reported.
4. Inspect station source/trust and report-location verification independently. Community stations remain unverified.
5. View history, filter a real offered fuel, change back to All fuels and load additional pages if available; verify dates/order/no duplicate rows.
6. Open evidence preview → complete gallery; check upload/report dates, broken-image/network recovery, full-screen back and pinch zoom. If no real photos exist, verify the informative empty gallery.
7. Confirm all public details/history/evidence are browsable without signing in or granting location just to read Details.
8. As guest, open private history links and report/Add actions; confirm login prompt and no private contribution data.
9. Sign in/restore the session. Inspect Profile counts including zero accounts and open My availability reports, My contributed stations and My photographic evidence.
10. Open report/station history → correct Details; contributed station → View on map; verify the same station is centered/selected/highlighted.
11. At a real listed Nerul station with GPS accuracy ≤35 m, submit one accurate offered-fuel report. Confirm Details/history/Nearby/Map and own statistics/history refresh.
12. Attach a real appropriate photo. Confirm successful upload updates public/own gallery and counts; interrupt an upload and retry the photo without resubmitting the report. Dismiss/reopen the existing preview to inspect its in-memory pending retry.
13. At a real unmapped station, repeat Phase 6 Add precise-GPS/location/duplicate review. Confirm unverified discovery, own contributed-station history/count and UNKNOWN initial availability. Do not create fictional records.
14. Exercise the existing five-minute report duplicate guard, poor GPS/distant-report rejection and unchanged VERIFIED/POSSIBLE effective-distance behavior without submitting inaccurate data.
15. Exercise Android location denial, permanent denial, services off, timeout/settings recovery and Add map tap/recenter. Do not simulate GPS to bypass contribution rules.
16. Exercise camera/gallery permissions, image replacement/validation, normalized retrieval and upload ownership/retry.
17. Log out while Profile/history/viewer is open: private identity/counts/history/viewer clear; public browsing still works.
18. Switch between two actual accounts, including a delayed/offline request and an open personal photo viewer. Confirm only the current account's contributions appear and old work cannot overwrite new state.
19. Disable/re-enable the API/network during Details/history/gallery/Profile loads, refresh and pagination; confirm retained successful pages, retry, no repeated page dispatch and recovery.
20. Complete the earlier actual-token-expiry refresh, installed-app email confirmation callback, background/resume/style recreation, laptop/phone LAN reachability and post-restart guest/session acceptance checks.

## 28. Deferred Phase 5.5, 6 and 7 acceptance

Earlier user-reported Android login/profile/session persistence and the older install record remain historical evidence, not newly repeated observations. The outstanding field GPS/report/current-state/photo/retry/permissions/logout/callback/token-refresh checks, real Add/duplicate validation and native Nearby search/filter/map acceptance remain pending. Phase 8 source authorization does not mark them complete. The unchanged historical Phase 5/5.5/6/7 reports retain their own counts and acceptance assessments.

## 29. Phase 8 completion percentage

**Scoped source implementation: 100%. Automated regression verification: complete. Defined real-database verification: complete. Phase 8 physical-device verification: not performed. Phase estimate including acceptance: 95%.** The reserved 5% represents the outstanding manual checklist, not a statistical confidence or test-coverage number. Device failures may require further fixes.

## 30. Updated overall project completion estimate

Continue ten equally weighted workstreams, with scores supported by functionality rather than test counts:

| Workstream | Phase 7 | Phase 8 | Reason for change |
|---|---:|---:|---|
| Android client foundation | 0.80 | 0.80 | No new physical foundation acceptance |
| Nerul mapping/discovery | 0.95 | 0.95 | Prior discovery capability retained |
| Zero-cost local setup | 0.90 | 0.90 | Existing local setup retained |
| Authentication/profile | 0.70 | **0.85** | Delivered contribution dashboard, counts, private histories and account-state isolation; actual token/callback acceptance still pending |
| Availability reporting | 0.45 | **0.65** | Delivered complete station context and public/personal report history with consistent current state; field submission acceptance still pending |
| Community station mapping | 0.85 | **0.90** | Delivered own contributed-station history with current trust and details/map navigation; real creation acceptance still pending |
| Geospatial verification | 0.75 | 0.75 | Rules preserved; no new field evidence |
| Photographic evidence | 0.45 | **0.65** | Delivered bounded gallery, full-screen zoom/retry and own photo history; physical capture/upload remains pending |
| Basic moderation | 0.00 | 0.00 | Not implemented |
| Free cloud deployment | 0.00 | 0.00 | Not implemented |
| **Total** | **5.85/10** | **6.45/10 = 64.5% → 65%** | Delivered read/display functionality only |

The historical overall estimate was 58.5% rounded to 59%. No credit is awarded for unperformed physical tests, moderation, deployment or merely increasing the number of passing tests.

## 31. Readiness assessment for Phase 9

The implementation, automated regressions, real database checks and debug build provide the engineering prerequisites for conditionally authorized Phase 9 development. Physical acceptance remains separate and is not a release/field sign-off. **This task stops after Phase 8; Phase 9 has not begun.** No unresolved code/environment blocker is known; complete the combined physical checklist before claiming full functional acceptance.
