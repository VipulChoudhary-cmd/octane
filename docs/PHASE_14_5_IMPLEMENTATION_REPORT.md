# Octane Phase 14.5 · Local manual review

The working tree includes the earlier design work and Phase 14. This checkpoint uses the real development database. It adds no demonstration switch, mock GPS, alternative availability engine or cloud resources. No commit, push, deployment, production migration or production configuration change was performed.

## Local Android runbook

- Installed **Octane Local 14.5** on the USB RMX2001. The debug APK is `D:\octane\.local\phone14\Octane-Local-14.5.apk`. Android ID `com.example.octane.local14`, version 0.1.0 code 10. Replaces only the earlier local build. Production uses `com.example.octane`.
- Start Docker Desktop. From PowerShell in `D:\octane` run the following as needed. The compose overlay is essential for local authentication and storage. The containers keep running after the terminal closes.

```powershell
.\.local\phone14\Start.cmd
# Connect the unlocked phone with USB debugging authorized.
.\.local\phone14\Install.cmd
# For subsequent reconnections without reinstalling
.\.local\phone14\Connect.cmd
# When finished
.\.local\phone14\Stop.cmd
```

The local-only Flutter copy in `.local/phone14/mobile` uses a dedicated callback, trusts the local certificate and checks both endpoints before startup. ADB reverse maps device port 18443 to loopback HTTPS on Windows. The API is `https://127.0.0.1:18443/api/v1`. Auth uses the same origin. There is no dependency on the laptop's Wi-Fi IP. Keep USB, laptop and Docker active. For an actual community field submission take the running laptop with you. Map tiles and external directions may need internet. Stop removes the reverse mapping and stops containers without deleting volumes. Don't publish the ignored folder, local keys, account file or dumps.

Use the **reviewer** entry from `.local/phone14/accounts.json` in the local app. Driver and observer are ordinary accounts. To provision another account, sign in locally to create its profile, confirm the development database target and match the linked UUID. Only a trusted local operator should run these commands. Substitute the internal profile UUID from list, then refresh the profile.

```powershell
docker compose -f docker-compose.yml -f .local/phone14/compose.yaml exec backend python -m scripts.manage_administrators list
docker compose -f docker-compose.yml -f .local/phone14/compose.yaml exec backend python -m scripts.manage_administrators grant --user-id <profile-uuid> --reason "Local operational review"
```

Use `revoke` in place of `grant` to withdraw the role. Last active linked administrator and suspended grants are protected. Do not use production credentials.

## Permissions and operational behaviour

| Operation | Guest | Active community account | Active administrator |
|---|---|---|---|
| Public discovery and station detail | Yes | Yes | Yes |
| Ordinary reports and confirmations | No | Existing rules | Same rules when override off |
| Remote single or batch update | No | No | Active offered products, reason required |
| Repeat matching status inside duplicate window | No | Blocked by normal duplicate checks | Explicit override only on remote path |
| Remote confirmation including own report | No | No | Current report only, reason required, once per administrator and fuel |
| Station, report, evidence, account and audit tools | No | No | Authorized management only |
| Grant or revoke role | No | No | Trusted CLI only |

- The app reads the signed-in profile. Override defaults on for administrators and remembers the preference by account. The switch changes reporting and confirmation behaviour. Management remains role-gated. A stale display never grants permission.
- FastAPI validates authentication and resolves the local user. Suspension blocks protected routes. Every privileged request checks the database role under a shared lock, including replay requests. JWT metadata, supplied user IDs and client switches cannot grant privileges. Administrative evidence uploads recheck access.
- An administrative report can omit both location and evidence. A voluntary fix preserves actual coordinates, accuracy and distance. Remote reports always carry ADMIN attribution. Community checks retain the accuracy limit of 35 m, verified/possible thresholds of 50/150 m under existing distance rules, duplicate prevention and existing evidence workflow.
- Remote batches use one transaction, fuel locks, one report per product and a persisted idempotency receipt. A matching retry returns the saved result. Reusing a key for different content fails. Optional photo uploads are separate from the committed report. Administrative confirmations are audit events and never increase community counts or reset freshness.
- Existing moderation audit retains actor, action, target, timestamp, before/after data, source and reason. A committed entry is exposed as COMMITTED. Rejected attempts roll back and are not a durable failure log. CLI role changes identify the CLI source. There is no admin audit edit/delete route. Restore hidden reports or photographs, reactivate stations or accounts, or enter a reasoned correction based on history. Permanent evidence deletion cannot be undone through restore.

## Implementation and changed files

Paths below are relative to the project. Existing uncommitted changes overlap these files.

- **A–B** · `backend/app/api/deps.py`, `api/v1/router.py` and endpoints `operations.py`, `moderation.py`, `reports.py`, `images.py`, `stations.py` under the same app. Services for contribution history, reliability and station discovery, station schema, user, fuel station, report, image and reliability models, readiness in `main.py`, `backend/scripts/manage_administrators.py` and `backend/tests/test_phase11.py`. Dashboard shows active stations, registered application profiles, seven-day report and action counts and a PostGIS connection result. No invented review queue.
- **A–B** · Flutter under `mobile/lib` uses `features/admin/{operations,admin_screen}.dart` and `routing/app_router.dart`. Search stations, reports, accounts and activity. Edit a map pin and metadata, manage offered products and verify stations. Review images and moderation history. Suspend or reactivate non-admin accounts. Self-suspension and direct suspension of administrators are blocked.
- **C** · `features/map/map_screen.dart` and `features/stations/discovery_tools.dart` add a collapsed sheet, two intermediate stops and an expanded list, fuel chips, sorting, visibility and station actions. Existing MapLibre viewport, debounce, cluster and adaptive location code remains. Distances are straight-line.
- **D–E** · `features/stations/{station_details_screen,station_location_picker,report_availability_sheet,station_repository,station,fuel_status}.dart`. Loading skeleton, freshness, attribution, favourites, navigation, confirmation, optional admin fix and photo, explicit duplicate switch and summary. Existing image processing and upload retry paths retained.
- **F–G** · `app.dart`, `core/theme/app_theme.dart`, `features/profile/profile_screen.dart`, discovery tools and `mobile/test/history_test.dart`. Material 3, Public Sans, saved appearance and filters, non-colour status cues, reduced motion, account-aware controls and logout reset.
- **H** · `backend/migrations/versions/20261215_07_operations.py`, this report, `PROJECT_CONTEXT.md` and private local build/connection scripts.

### API and schema

Under `/api/v1/admin`, GET overview and users, POST users/{uid}/status, POST stations, PATCH stations/{sid}, POST stations/{sid}/status, POST availability and POST confirmations. Station creation, availability and confirmations take an Idempotency-Key UUID. Availability accepts one to nine distinct items. Existing station, report and audit lists support q. Confirmation eligibility includes the administrator's own administrative confirmation state. Public fuel data identifies administrative origin.

Local Docker database `db:5432/octane` was checked before migration. The local test database is separate. Phase 14 revision `20261215_06` precedes `20261215_07`. The latter adds users.suspended and fuel_stations.active, ADMIN source and verification, all-or-none report fixes with null fixes allowed only for ADMIN, paired nullable image coordinates/accuracy and new receipt operations. The existing current availability view ranks visible eligible reports including ADMIN with unchanged freshness windows. Hiding a report removes it from ranking. No historical records require deletion.

Local pre-14.5 backup is `.local/backups/before145-20261215234845.dump`. For a future local upgrade first verify the Docker database and auth target, take a fresh backup, then run the following in the project root. Both local databases already reached 07.

```powershell
docker compose -f docker-compose.yml -f .local/phone14/compose.yaml exec backend alembic current
docker compose -f docker-compose.yml -f .local/phone14/compose.yaml exec backend alembic upgrade 20261215_07
docker compose -f docker-compose.yml -f .local/phone14/compose.yaml exec backend alembic current
```

## Validation results

- Backend suite against isolated PostgreSQL/PostGIS with revision 07 passed 370 tests. The final run disabled the pytest disk cache and reported one Starlette test-client deprecation warning. Targeted local checks passed 2/2 including the admin endpoint authorization matrix and a temporary transaction scenario. Exercised station editing, remote batch without GPS or image, optional location and image, concurrent replay, changed payload conflict, explicit repeat, self-confirmation with zero community increment, hide/restore, deactivation, suspension and role revocation. Moving the station in the test correctly caused 422 at the original coordinates. The ordinary report succeeded at the corrected position. These checks use test users and transactions.
- Flutter analysis found no issues. Existing Flutter suite passed 147 tests, including layout and history checks. Adjusted the loading assertion to check the accessible loading label after introducing the skeleton. No separate regression suite.
- Live local HTTPS checks verified development health, readiness, PostGIS, authentication, all three profiles, privileged access, eight stations and nine catalog fuels. Existing local sample data includes multi-fuel records and photo evidence. Some stations have no products and need fuel assignment before reporting.
- Flutter debug build succeeded using the staged local copy with `flutter build apk --debug --build-number=10 --no-pub --dart-define-from-file=../defines.json`. Verified package, v2 signature and compiled kernel containing the loopback API, local client key, callback and CA. Known production API and configured cloud auth host were absent. SHA-256 `D1215E504FC5C7907E49731AB4B728507EE7503F693DB409C80ADE5B9D2D93AF`. ADB install, launch, foreground package and USB reverse checked.

## Device testing and outstanding checks

The first on-device pass found a duplicate shell navigator when opening station details from management. Station details and gallery now use root routes with the existing navigation bar. Retested the station search, fuel offering list and details on RMX2001. The admin review title was clipped and raw import metadata obscured station actions. The title is shorter and provenance details expand on demand. Updated the corresponding source-label check in mobile/test/phase10_moderation_test.dart.

A real local reviewer submission from the phone set HPCL Palm Beach Fuel Station petrol and diesel to Available with reason "Local device workflow check". No photo or location was submitted. The station refreshed with administrator attribution. Confirmed the petrol report from the same account and saw zero community confirmations. This leaves two local test records and their audit trail. These statuses are test inputs, not verified pump conditions.

On the map, the coverage fallback moves only the camera toward Nerul when the initial nearby search is empty outside the catalog area. The recenter control still returns to the device. The location used by community checks is unchanged. Map controller search now keeps a nearby radius at street zoom unless results were truncated. MapLibre's native attribution button moved away from the upper left, below the station sheet. The credit dialog in features/stations/osm_attribution.dart includes OpenFreeMap, OpenMapTiles and OpenStreetMap. The offline banner provides an explicit retry. The multi-fuel dropdowns have separate padding to prevent overlapping labels.

A startup location timeout also occurred on the phone. The browsing controller now uses a camera anchor distinct from an optional genuine GPS reading. After eight seconds without a fix it can browse the catalog without showing a distance. Reporting still requests an independent high accuracy fix for the community route. Recenter to retry GPS.

Actual RMX2001 screen captures are stored locally in `.local/phone14/Review-14.5`. These are from successive device test passes. Earlier captures may show the prior management title or tighter field spacing. Keep captures private since they may include map locations, test profile IDs and review information.

The physical map showed eight stations after browsing coverage. Opened a pump pin, reviewed the sample photo thumbnail and switched between light and dark appearance. The phone retained light appearance across an APK update. With the override disabled a real out-of-range GPS reading was shown and the attempted ordinary report was rejected. Re-enabled override and inspected the multi-fuel layout again. Changed Android symbol scaling for screen density and adjusted cluster lettering after the phone review.

Remaining field checks include a successful in-range community report, camera capture and retry on the road, external directions, sustained GPS/battery and slow-network testing. A disconnected USB tunnel can still show offline or stale cached results. Use Connect.cmd and refresh. Automated checks and selected device interactions do not establish full device acceptance.

### Follow-up review

Build 8 displayed numbered clusters, individual pump symbols and eight stations. Selecting regular petrol reduced the result to three stations. After a disconnected cold launch the favourite, fuel choice and launch preference survived. Cached station results and favourites were visible with offline notices. The directions menu listed driving, two-wheeler, installed maps and coordinate copy. No destination was handed to an external service during this test.

The follow-up API pass used real local authentication and HTTPS. Guest and ordinary access to all six administrative lists was denied. It hid and restored the sample photo and a local admin report, verified public counts and rollback of the affected fuel state, suspended and reactivated the observer, and deactivated and reactivated HP Petrol Pump. All eight changes remain in audit history and the final public catalog returned to eight stations. No permanent deletion. The temporary transaction test accounts for station relocation by checking rejection at the previous location and success at the new one.

Build 9 addresses missing role controls after returning online, cache eviction after local station deactivation, crowded favourite rows, offline time formatting, account-specific visibility and sorting preferences, and audit readability. Grouped source identifiers and before/after details are available on demand. The moderation widget tests now inject the existing in-memory photo store so test scopes avoid opening multiple device databases. Updated files also include mobile/lib/features/stations/discovery_format.dart and mobile/test/phase10_moderation_test.dart.

On build 9, the offline cold start retained a petrol-only subset of three stations and showed an offline notice. Restoring the tunnel and refreshing restored both network data and the role-gated dashboard. Checked the favourite, expanded activity details, user and report lists, hidden-unavailable control and latest-report sorting. Removed the test favourite, cleared test fuel preferences and restored Recommended order with all eight stations visible. The aged sample data did not provide an all-unavailable fresh station for testing exclusion on the device.

Build 10 rounds map coordinates to six decimal places for display only, revises field labels and spacing in the station editor, simplifies administrative confirmation wording and allows the fully expanded sheet to cover the map notice. Final Flutter analysis and 147 tests passed. The Android APK is locally signed and locked to the USB test stack. Deployment awaits explicit approval.

## Manual review checklist

1. Sign in as reviewer. Check **Profile → Administrator review** or the map shield. Confirm live totals and default administrative override. Deny location and use **Stations & availability** even when Nearby is empty. Search Indian Oil Auto Care Centre. Open station details and scroll to **Administrative update**.
2. Submit one fuel with a reason, no photo and no fix. Verify ADMIN in history, current state, dashboard and activity search. Try the same update again within five minutes. Check rejection, then intentionally permit a repeat. Check a required reason, optional real location and optional photo separately.
3. Select **Report more fuels**. Change two statuses and leave another unchanged. Check each product and the audit entries. Try Admin confirm on your own current report. Verify the community count stays fixed. Confirm again after refreshing and check the prior confirmation is recognized.
4. Disable override. Check ordinary GPS, proximity, evidence, self-confirmation and duplicate handling. Log in as driver and observer separately. Confirm no admin tools. At an actual station use a genuine fix and photo, review accuracy, progress, compressed upload, history, thumbnail and another account's confirmation. Test interrupted uploads and pending retry. Never submit invented community evidence.
5. In management add a local station in scope, edit its name and pin, change offered fuels, test verify/unverify and suggestions, then deactivate and reactivate. Check public discovery and historical data after refresh. Hide and restore a report and verify recalculation. Preview and hide/restore a photograph. Avoid permanent deletion.
6. Search users, suspend and reactivate the observer, verify protected requests across sessions and inspect role and activity history. Use a second active administrator before testing CLI revocation. Review reason, timestamp and previous/new values.
7. Pan, zoom, select markers, inspect clusters, recenter and drag through all three sheet positions. Try empty results and filters, hide unavailable, recommended/nearest/latest, preferred fuels on relaunch, favourites and directions. Check freshness and straight-line labels. Compare slow pans with rapid pans for debounce and camera stability.
8. Warm the cache, disconnect USB, open cached stations and verify read-only behaviour and stale labels. Reconnect using Connect.cmd and refresh. Test network retries without duplicate writes. Check foreground GPS behaviour, back, keyboard, large text, light/dark theme persistence, logout and account switching.

## Future production procedure · authorization required

1. Local configuration review found origin `github.com/synkline/octane.git`, branch main, and `render.yaml` defining octane-nerul, Docker root backend, /ready and automatic deployment off. Verify live GitHub branch protection, Render service, current commit, deploy settings and actual HTTPS host in the authorized session. Live cloud configuration was not queried.
2. Verify production Supabase project identity and migration history, PostGIS, private octane-evidence bucket, JWT algorithm, issuer/JWKS, auth callbacks, Android client publishable key and storage access. Compare Render ENVIRONMENT, DEBUG, CORS_ORIGINS, DATABASE_URL, SUPABASE_URL, SUPABASE_JWT_ALGORITHM, STORAGE_PROVIDER, STORAGE_BUCKET, STORAGE_SECRET and IMAGE_MAX_PIXELS privately. Keep backend secrets out of the app.
3. Take a restorable production database backup and independent evidence object backup. Record counts, revision, release signing certificate and prior backend commit. Rehearse restore and upgrade on an isolated copy. Confirm 05 or the actual predecessor before applying 06 then 07. Never stamp around missing migrations.
4. After explicit approval review `git status --short`, `git diff --check`, tests and each changed file, including earlier uncommitted work. Stage only intended sources, migrations, fonts, tests and documentation. Review `git diff --cached` for secrets. Commit the reviewed work and push the approved branch to origin using the repository's review rules. Exclude .local, dumps, builds, credentials and private captures.
5. Coordinate a write pause. From the approved backend revision with the confirmed production connection run `alembic current`, `alembic upgrade 20261215_06` if behind, then `alembic upgrade 20261215_07` and `alembic current`. Deploy the same commit manually in Render. The new server requires 07. Older servers may mishandle nullable fixes and older apps may omit ADMIN labels. Gate rollout accordingly.
6. Check /health, /ready, public catalog, authentication, normal 403 on admin endpoints, administrator overview, signed evidence access, profile, map and historical data. Compare counts and attribution before resuming writes.
7. Build from canonical mobile sources only. Confirm the production API (expected `https://octane-nerul.onrender.com/api/v1`), project auth URL and publishable client key in a new private production defines file. Do not reuse LAN or USB defines. Use the existing release keystore via key.properties or configured release environment. Increase version code above the installed production version. Run `flutter build apk --release --dart-define-from-file=<private-production-file> --build-number=<higher-code>`. Verify com.example.octane, signature certificate match and compiled endpoints before an in-place update. Never uninstall to force a signing mismatch.
8. Verify operation over cellular with USB removed, laptop off and no Docker. Check login, current data, remote admin workflow, normal GPS rules, navigation, evidence and recovery after connectivity loss.
9. If validation fails, stop writes, retain diagnostics and capture new changes. Prefer a compatible forward correction. Revision 07 deliberately blocks lossy downgrade. If required restore the verified snapshot and corresponding evidence to a controlled recovery target, reconcile intervening data, switch back to the matching backend revision and compatible signed client, then verify readiness and counts before reopening. Never blindly overwrite newer user data.
