# Octane Phase 14 implementation report

15 December 2026 · Local implementation, physical acceptance pending

## Audit and scope

The checkout included uncommitted Phase 13A UI, font, test and documentation work. Those changes were retained. The current stack remains Flutter, Riverpod, MapLibre, Drift, Dio, FastAPI, SQLAlchemy, Pydantic, PostgreSQL and PostGIS with Docker Compose. The actual Drift database lives in the pending photo store. The older in-memory LocalStorage scaffold is unused here.

Nearby already supported multiple fuels, search debouncing, bounded queries, server filtering, straight-line distances, freshness and response generation guards. Map used a fixed nearby query and recreated annotation batches. GPS was already requested on demand. Phase 10 already provided scoped receipts and manual exact-payload retries. Photos were optional and uploaded separately with one attachment per report. Phase 11 added deletion tombstones. Existing authentication, role checks, moderation, history, OSM attribution and pending photo recovery remain in place.

## Mobile changes

| Area | Implementation and limits |
| --- | --- |
| Preferred fuels | Tune on Map or Nearby, choose catalog fuels, enable Apply on launch if desired, then Save and apply. Reset then save clears them. Show all fuels and Nearby chips override the current selection. |
| Favourites | Star a preview or detail. Tune → Favourites loads details by unique station ID. A failed or deleted record can still be unstarred. Guest and each user have separate local keys. |
| Directions | Android external HTTPS handoff, driving or two-wheeler where available, detected geo handler and copy option. Coordinates must be finite and within geographic bounds. |
| Visibility | Map and Nearby share the active fuel IDs and hide switch. Existing Nearby search, verification, availability and radius fields remain list-specific. Favourites and direct details remain accessible. |
| Sorting | Recommended, Nearest and Latest report apply to the bounded Nearby result. No new station-wide availability claim. |
| Map | Native clustered GeoJSON source through zoom 13, neutral count, tap to zoom, individual existing sprites above that zoom. Reuse source, redraw after style reload and update selection separately from the camera. |
| Viewport | Camera idle plus 400 ms, centre-to-corner extent with 25% buffer and minimum 500 m. Reuses public nearby API, maximum from server policy, up to 200 rows. Partial coverage is flagged. Overlapping requests reuse coverage, obsolete requests use Dio cancellation and generation checks. |
| Location | Initial map fix uses medium accuracy. Nearby reuses a browsing fix or requests a one-shot fix. Native location display is suspended outside resumed state and permissions rechecked on return. No Dart polling loop or background tracking. High-accuracy fixes remain separate for contributions. |
| Read-only cache | Public catalog and up to 500 stations, with a 65,536-character per-record cap. Failed requests never clear the cache. Details 404 evicts that station. |
| Images | One picker transformation at quality 88, longest side capped at 1920 instead of 2200. New authorized preview route and bounded Flutter memory cache. No persistent thumbnail files. |
| Contributions | Current report confirmations and independent per-fuel batch statuses use the existing design and single-report checks. |

### Filtering and ordering

Selected catalog products match any offered selection. With no selection use all offered products. Hide only if there is at least one match and every match is definitively unavailable. A matching unknown, limited, stale, future-dated or undated report keeps the station visible. No offerings plus no selection stays visible. A definitive available match ranks first, then uncertain, then all unavailable. Distance breaks ties, then stable ID. Latest uses the newest applicable non-future timestamp, then distance and ID. Missing values sort last. Existing six-hour stale policy remains unchanged. Nearby's explicit server status filters keep their existing separate FRESH requirement for definitive statuses. Distances are geographic, never driving distances.

### Privacy and dependencies

Promoted existing transitive packages shared_preferences 2.5.6 and url_launcher 6.3.3 to direct dependencies. Shared preferences store IDs and launch choice, never credentials. No Google SDK or API key. The [official Maps URL contract](https://developers.google.com/maps/documentation/urls/get-started) supports an HTTPS destination and travel mode with browser fallback. The [Android common intents guide](https://developer.android.com/guide/components/intents-common#Maps) describes geo links. Android visibility is restricted to a VIEW query for geo alongside the existing text query. No extra permission. Only the destination and requested mode leave Octane. The provider chooses the origin. See README for clipboard and device storage disclosures. MapLibre, provider and OSM attribution remain unchanged.

### Storage and retries

Drift schema 1 → 2 creates public_cache alongside pending_photos without resetting it. Successful public reads update rows by ID with request-start timestamps to guard against late writes. Search distance is stripped before persistence and recalculated offline. No private history, images, tokens, raw user coordinates or report queue in this cache. Corrupt rows are skipped. Database failure may leave no cache. Cached details omit live history totals. Offline reads show local timestamps and partial coverage. The visible cached view retries public reads on resume and every 45 seconds in foreground. Manual refresh also works. A successful read clears its notice. No tile download, exhaustive coverage or automatic reconciliation of all out-of-view stations. A cold location-based search still needs a location fix. Cache age and availability age differ.

Dio public GETs retry connection/transport timeouts and HTTP 408, 429, 502, 503, 504 at most twice, connection errors once. Delay starts at 350 ms, doubles and adds up to 249 ms jitter. Retry-After beyond five seconds stops retry. Obsolete viewport requests can cancel during delay. Protected reads and ordinary writes have no general replay. Confirmation retries one lost receive response with the identical keyed JSON after 500 ms. Report and batch recovery is manual within the open form. A process exit loses an unresolved in-memory intent. The existing pending-photo workflow remains restricted to already accepted reports. No offline contribution, confirmation or later automatic submission.

## API and database

All paths relative to /api/v1. Existing single POST /reports/availability and station endpoints remain compatible.

* GET /reports/confirmations/{station_id} requires login, returns current report references, status, eligibility and separate counts. Responses are private and no-store.
* POST /reports/confirmations requires authentication, UUID Idempotency-Key, report, station, fuel, coordinates and accuracy. Scoped station, active offering, visible applicable current report, author exclusion, verification, transaction locks and a unique report/user/fuel key guard creation. The table stores distance, accuracy, verification and server time, without the confirming user's raw coordinates. It never updates availability, freshness, original report or evidence.
* POST /reports/batch requires login and UUID Idempotency-Key. Submit station, coordinates, accuracy and 2–9 distinct items with fuel_type_id and availability_status. Shared single-report validation runs in sorted fuel ID order to avoid competing lock orders. The first business failure identifies the fuel. Pydantic validation identifies invalid fields by item index. All records and the receipt commit once or roll back together. The response retains input order and distinct IDs.
* GET /images/{image_id}?preview=true uses the same visibility, parent and storage checks as the full image. A worker generates a JPEG at most 480 pixels per side from sanitized bytes. Detailed viewing still requests the original sanitized image. No-store remains enforced on the server. Flutter segregates decoded image keys by revision and auth generation. A disk cache would conflict with the existing no-store and moderation model. Backend generation still reads the original from storage.

Alembic 20261215_06 adds report_confirmations and widens ck_receipt_resource to CONFIRM and BATCH. No availability view change. Existing user/operation/UUID receipts use validated payload hashes and transaction-scoped PostgreSQL advisory locks. Identical repeats replay the original response, changed inputs conflict. Receipt and resource commit together. As before, no automatic expiry. User or linked resource deletion cascades receipts. Batch links to the station, confirmation to the report. Downgrade refuses destructive data loss. Restore a verified pre-upgrade backup if rollback is required.

GPS defaults remain 35 m maximum accuracy, effective distance max(0, raw − accuracy), VERIFIED through 50 m and POSSIBLE through 150 m. MISMATCH is rejected. The existing same-user/station/fuel/status guard remains five minutes and 50 m. The app requests fresh high accuracy and rejects device fixes older than 20 seconds. Exact retries reuse the original request. The server verifies submitted values with PostGIS and cannot independently attest a handset's timestamp or physical presence.

Only the primary fuel receives an optional photo after commit. Other fuels receive no photo. Upload failure leaves accepted reports intact and retries only that attachment. JPEG, PNG and WebP, 8 MB input, server decoding and pixel checks, EXIF transpose and stripping and existing 2 MB processed limit remain. No client integrity hash or required EXIF metadata was found. No additional lossy retry pass. Photo readability and device orientation still need physical checks.

## Setup and verification

Back up the intended database first and verify the connection target. Only the isolated octane_phase6_test database was upgraded here. Run from the project root with local environment configured. Ensure the ignored mobile defines select the intended development API and public Supabase configuration.

```powershell
docker compose up -d --build
docker compose exec -T backend alembic upgrade head
docker compose exec -T backend alembic current
Set-Location mobile
flutter pub get
flutter analyze --no-pub
flutter test --no-pub -r expanded
flutter build apk --debug --no-pub --dart-define-from-file=../.local/mobile-defines.json
flutter run --dart-define-from-file=../.local/mobile-defines.json
```

For existing isolated database fixtures use the README test command from the repository root. Never point test fixtures at production.

* Baseline Flutter analysis clean, 147 tests passed. Local Python baseline 164 passed, 206 database tests skipped.
* Docker PostGIS upgrade from 20261212_05 succeeded. Existing backend suite 370 passed with one Starlette test client deprecation warning. A separate temporary authenticated smoke check passed concurrent replay, payload conflict, invalid-fuel rollback, individual IDs, duplicate guard, own/repeat/superseded confirmation rejection, GPS, authentication, counts and thumbnail decoding.
* Temporary Flutter checks passed for stale response suppression, overlapping viewport reuse, handoff parameters, cache fallback via in-memory Drift and simulated transport failure, recommendation/filter behaviour, mock preference loading and star removal. These were focused checks, not a new committed suite.
* Offline dependency resolution and formatting passed. Final flutter analyze --no-pub found no issues. All 147 existing Flutter tests passed. Android debug APK built at mobile/build/app/outputs/flutter-apk/app-debug.apk with Gradle native-access warnings. An intermediate guest-button label failure and three post-report refresh timeouts were corrected before the passing run. No physical Android device was attached.

## Outstanding field checks

1. Use a test backend with the new migration. Verify fresh install and upgrade from Drift v1 with an existing pending photo. Save two fuels and favourites, restart, switch accounts, reset, and delete a test station.
2. Pan and zoom rapidly across boundaries, test partial results, style reload, individual selection and cluster counts. Toggle fuels and hide. Check attribution, large text, light and dark modes.
3. Open directions in each available mode and browser, compare exact destination, copy, return to selection. Revoke location, background and resume. Measure battery and responsiveness on Android.
4. Warm the cache, disconnect, restart, inspect labels, empty areas and unavailable writes, then reconnect. Confirm fresh reads replace notices without changing filters.
5. With two test accounts, submit different statuses for two products and a primary-only photo. Simulate a lost response and a failed upload. Check duplicate guard, recovery, camera rotation, small text readability, moderation and image revocation. Confirm as the second user and verify the original timestamp stays unchanged.

Ready for controlled device testing after local migration and configuration. No physical device was detected. No real-world GPS, camera, native rendering, provider handoff, battery, bandwidth or deployment acceptance claim.

Excluded work remains out of scope. No confidence or reputation scoring, expiry changes, route discovery, queues for CNG, alerts, extra classifications, prices, crash services, general query or indexing changes, new regression suite, offline submissions, background report sync, basemap downloads, redesign, deployment or infrastructure changes. No commit or push.
