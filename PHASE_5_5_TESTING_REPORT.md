# Octane — Phase 5.5 testing and stabilization

Date: **2026-12-10 (Asia/Calcutta)**. Scope: existing Phases 1–5, Android only, Nerul, Navi Mumbai, local Docker, zero paid services. **Phase 6 remains on hold pending the user's approval.**

## Executive summary

**Phase 5.5 status: BLOCKED on remaining session, token-refresh and Nerul field acceptance.** Independently executable backend/database and Flutter checks have passed. The user reports successfully logging in and creating a profile on the Android app; this is recorded as user-observed acceptance, while session restoration, refresh and location-based reporting remain unverified.

The rebuilt Docker backend passes **76 tests, zero skips**, including **16 real PostgreSQL/PostGIS cases**. Full Flutter analysis is clean; **16 Flutter tests pass**. Existing data was backed up before the migration; original development row counts and historical identities/contribution relationships in a restored clone were preserved. Supabase public configuration, email settings and ES256 JWKS are reachable. The user reports successful registration/login and profile creation in the app. Token refresh and phone GPS/reporting at a seeded station remain unverified.

Existing uncommitted Phase 5 work and the debug HTTP override were preserved. No commit, database reset, volume deletion, paid service, Phase 6 feature or broad refactor was performed.

## Verification status

| Category | Result | Evidence and limits |
|---|---|---|
| Docker Engine / Compose configuration | PASSED | Docker Engine 29.10.1; Compose config validates; DB/backend start using existing volumes |
| Backend build and startup | PASSED | Clean Docker image rebuild from requirements; API available at port 8000 |
| PostgreSQL / PostGIS / connectivity | PASSED | PostgreSQL 16.4; PostGIS 3.4; live readiness reports both available |
| Backend environment loading | PASSED | Optional root `.env` loaded by Compose; DB uses service `db`; Supabase URL/algorithm loaded without printing credentials |
| Health readiness | PASSED | Live healthy API; unit outage/missing-PostGIS checks and real failed PostgreSQL connection return 503/degraded |
| Database migrations | PASSED | Fresh test database, existing development DB and restored legacy clone reach revision `20261210_01` |
| Data preservation | PASSED | Development counts unchanged; legacy row snapshots and station/report/image ownership preserved |
| Complete backend test suite | PASSED | 76 passed in rebuilt Docker backend, zero skipped |
| PostGIS integration suite | PASSED | 16 real DB cases; other 60 checks use unit/mocked components where appropriate |
| Profile uniqueness / concurrency | PASSED | Eight simultaneous first accesses yield one independent local profile; edits/default USER role retained; email collision rejected |
| Photo ownership / retries | PASSED | Real DB: A creates report; B upload 403; A upload 201/retry 200; B existing-image retry 403; unauthenticated upload 401 |
| Flutter dependency resolution | PASSED | `flutter pub get`; dependency upgrades were not required |
| Full Flutter analysis | PASSED | No issues found |
| Full Flutter tests | PASSED | 16 passed; SDK/auth, network and native-location doubles do not prove device behavior |
| Android debug APK build | PASSED | Supabase/LAN-configured debug APK built successfully; final Gradle build 5m16s |
| Merged Android manifest | PASSED | Fine/coarse and INTERNET present; no background location; debug HTTP and Auth callback present; min SDK 24 / target 36 |
| Supabase project / JWKS / email configuration | PASSED | User created project; public key works; ES256 advertised; signups/email enabled; confirmation required |
| Real Supabase invalid credentials | PASSED | Actual password grant for nonexistent test account returns 400 / invalid_credentials |
| Phone-to-laptop Wi-Fi connectivity | PASSED | User opened LAN /health on phone and reported healthy / database_connected=true |
| Real Supabase registration / login / local profile | PASSED | User reports logging in and creating a profile in the installed app; session-token inspection is not exposed |
| Logout / guest state | NOT RUN | No user-observed logout yet |
| Confirmation delivery / Android callback | BLOCKED | Needs user inbox and installed app; dashboard allowlist reported configured by user |
| Real session restoration | PASSED | User reports profile remained signed in after USB disconnect, app close and reopen |
| Token refresh after expiry | BLOCKED | Restart restoration passed; a protected request after access-token expiry is still needed |
| Android installation / launch | PASSED | Debug APK installed with app data preserved and MainActivity launched on RMX2001 |
| Physical Android core workflow | BLOCKED | Login/profile and expected empty home-area results observed; precise GPS and station report/photo checks at Nerul remain pending |

## Environment configuration

- Workspace: `D:\octane`; Windows PowerShell; date/time reporting uses Asia/Calcutta.
- Host Python virtual environment: `backend\.venv`, Python 3.12.14. Rebuilt Docker backend uses Python 3.11.
- Flutter 3.47.5 / Dart 3.13.4; Android SDK at `D:\Android`, build tools 36.0.0, Android Studio bundled JDK 25; licenses accepted.
- Phone detected: RMX2001, Android 11/API 30. Device serial and local network addresses are intentionally omitted.
- API for the physical phone: `http://<laptop-LAN-IP>:8000/api/v1`. `10.0.2.2` is an emulator address, not the physical phone's backend.
- Supabase project uses ES256 and audience `authenticated`; the project reference and client key are intentionally omitted. Only the project URL and public client key are passed to Flutter.
- `.env`, `.local/mobile-defines.json`, backups and local logs remain ignored by Git. No passwords, access/refresh tokens, or private keys are recorded in this report.
- Flutter doctor reports missing Windows/web tooling; those targets are outside the Android scope.

## Review findings and fixes

1. **Missing Android location permissions:** added `ACCESS_FINE_LOCATION` and `ACCESS_COARSE_LOCATION` to the main manifest. Existing runtime code checks enabled services, requests permission, handles denial/permanent denial, and reads high-accuracy GPS. Added four channel-based tests for these branches. No background location permission was requested. The map now has a default 20-second GPS acquisition limit; the report form retains its 15-second limit and 35 m accuracy requirement.
2. **Misleading health:** both health routes now check DB and PostGIS by default. HTTP 503/degraded reflects essential dependency failure; `check_db=false` on the versioned endpoint explicitly reports liveness as `alive`. A real connection to an absent PostgreSQL database was tested without stopping the development DB.
3. **Photo ownership:** source already authorizes before consulting the existing-image retry. Added tests asserting no retry lookup occurs for a nonowner, and extended real PostGIS round-trip coverage through both accounts and unauthenticated upload. Public sanitized bytes/metadata remain public; profile fields are not included.
4. **Stale Flutter counter test:** replaced nonexistent `MyApp`/counter assertions with an Octane application guest-profile/registration navigation check. Real map rendering stays a device check.
5. **Stale DB fixture:** removed obsolete `auth.users` insertion/deletion from nearby-availability integration coverage. Fresh Phase 5 profiles do not depend on the mock Auth table.
6. **Compose settings:** removed obsolete `version`; optional root `.env` now reaches the container, including existing settings not individually listed in Compose. Explicit container database URLs still point at `db`.
7. **Documentation:** removed literal `+` from historical handoff heading; updated authoritative progress/setup sections and clearly marked Phase 5 results as historical. Test doubles and synthetic JWTs are distinguished from real service/device acceptance.
8. **Intermittent concurrent profile failure:** a repeated real DB run exposed PostgreSQL checking the unique email index before the subject-conflict handler, producing 409 for simultaneous requests from the same identity. After rollback the resolver now rereads only that verified subject and accepts the winner only if its email matches. Different subjects and failed email updates still return 409. Added deterministic regressions; all 76 tests pass and eight additional rounds of eight simultaneous first accesses passed (64 requests). This narrowly fixes profile creation; report concurrency remains deferred.

## Backend testing

Baseline before fixes/configuration: **52 passed, nine skipped** because `TEST_DATABASE_URL` was unset. Those skips were not counted as integration success.

Final Docker command, from `D:\octane`:

```powershell
docker compose exec -T backend env TEST_DATABASE_URL=postgresql+asyncpg://postgres:postgres@db:5432/octane_phase55_test pytest -q -p no:cacheprovider
```

Result: **76 passed, zero skipped**, one upstream Starlette/httpx test-client deprecation warning. The warning does not affect test outcomes; no dependency upgrade was needed.

Coverage includes nearby sorting/radius/coordinates/serialization/empty results; real availability persistence and freshness; valid, invalid, low-accuracy and distant reports; VERIFIED/POSSIBLE effective distances; duplicate rejection and expiry; invalid/unoffered fuel/station; profile uniqueness, role safety, edits and email conflict; signatures, expiry, issuer, audience, algorithm pinning and rejected identities; image formats/limits/normalization/EXIF removal/storage/retrieval/cleanup; owner retries and nonowner/guest rejection. JWT verification tests use generated test tokens; they are not live Supabase login verification.

No automated test confirms map tiles, camera hardware, inbox delivery or physical GPS accuracy. No test claims concurrency-safe duplicate-report submission.

## Database migration verification

- Inspected development state: previous Alembic revision `20260927_01`, legacy profile FK to `auth.users`, four stations, zero users/reports/images.
- Created and listed a PostgreSQL custom-format backup: `.local/backups/octane-phase55-before.dump`. The archive was successfully restored into `octane_phase55_upgrade`.
- Applied `20261210_01` to development without deleting data. Counts remained four stations and zero users/reports/images before user acceptance activity.
- Created `octane_phase55_test` separately, ran both init/seed scripts and existing migrations; no development data is used for test mutations.
- In the restored legacy clone, inserted a historical MODERATOR user, station ownership, report/item and image association. Full row snapshots before/after migration matched across users, stations, fuel catalog/offerings, reports/items, images and mock identities, allowing only the expected new null mapping column. User UUID/role and every original relationship stayed intact.
- Verified independent UUID default, unique `supabase_user_id` index, removed legacy profile FK and retained mock table.
- Verified real concurrent profile creation, repeat retrieval, local-name preservation, unique identity behavior and email-collision rejection.
- Confirmed geography GiST indexes on station, report and image locations. Real distance queries returned approximately 26.89, 537.51, 540.59 and 1034.75 m from the Nerul anchor, and integration queries exercised `ST_DWithin`/`ST_Distance`.
- Existing initialization SQL is still the schema bootstrap; Alembic is not a full empty-database schema installer. Migration remains forward-only. The two isolated databases are retained for inspection; none was dropped.

## Flutter and Android results

```powershell
Set-Location D:\octane\mobile
flutter pub get
flutter analyze
flutter test
```

Dependency resolution passed; full analysis clean; **16 tests passed**. Four added native-channel tests cover disabled services, denial, permanent denial and permission-grant coordinates/accuracy. Existing auth tests cover current tokens, guest/account changes, no automatic write replay after 401, pending-photo clearing, login validation/return and confirmation messaging. Widget tests use controlled dependencies.

Android build: **PASSED**. `flutter build apk --debug --no-pub --dart-define-from-file=../.local/mobile-defines.json` produced `mobile/build/app/outputs/flutter-apk/app-debug.apk`. The initial dependency-download build was interrupted after public configuration became available; the configured verbose build completed successfully in 5m16s. Java native-access and Gradle deprecation warnings were nonfatal; no build compatibility change was required. Local diagnostics are in ignored `.local/android-build.log`.

Merged debug manifest: **PASSED**. Inspected `mobile/build/app/intermediates/merged_manifests/debug/processDebugManifest/AndroidManifest.xml`: fine/coarse location and Internet permissions, no background location permission, debug cleartext override, Supabase callback, min SDK 24 and target SDK 36. Camera/audio permissions come from existing plugins; this phase added only foreground location permissions.

## Live Supabase verification and setup walkthrough

Configuration and actual invalid-credentials rejection: **PASSED**. Other real user flows: **BLOCKED** until user-entered test credentials and inbox interaction are available. Public settings/JWKS and a rejected login do not prove successful authentication end to end.

The user has already created the project and supplied its public configuration. For reproduction:

1. Sign into [Supabase Dashboard](https://supabase.com/dashboard); create an organization on **Free**, then a project such as `octane-dev`. Select a nearby region and save the generated database password privately. The [Free plan](https://supabase.com/pricing) is sufficient; do not upgrade or add paid services.
2. Under **Settings → API Keys**, copy the **publishable** key and locate the Project URL via Connect/API settings. Use only the public URL/key in the mobile configuration. [API key documentation](https://supabase.com/docs/guides/getting-started/api-keys).
3. Under **Authentication → Sign In / Providers → Email**, enable email/password and new signups; use a password meeting the dashboard policy and at least eight characters for this app. Confirmation is currently enabled. [Email/password documentation](https://supabase.com/docs/guides/auth/passwords).
4. Under **Authentication → URL Configuration → Redirect URLs**, add exactly `io.octane.app://auth-callback/`. Leave the default confirmation link template in place. Open confirmation on the phone with the installed app; if confirmed on another device, return to the app and log in. [Redirect documentation](https://supabase.com/docs/guides/auth/redirect-urls).
5. Under **Authentication → Signing Keys**, inspect **Current/Active**. ECC/P-256 means `ES256`; RSA means `RS256`. Standby keys are not the active signer. This project advertises ES256 and the user confirmed its active key type. Keep `SUPABASE_JWT_SECRET` empty for these algorithms. [Signing keys](https://supabase.com/docs/guides/auth/signing-keys).
6. Supabase stores authentication only. Do not apply Octane SQL to Supabase or configure Supabase Storage. All application data stays local.
7. Default Supabase email delivery is limited to project-team addresses and currently two messages/hour. First test with the account email used for Supabase. For a second account with confirmation enabled, use another project-team member's address within the free team's limits, or configure an existing no-cost SMTP option. Do not purchase SMTP/domain services for this phase. If email cannot be delivered, record that check as BLOCKED; optional confirmation-off development testing must be recorded separately. [Default email restrictions](https://supabase.com/docs/guides/auth/auth-smtp).

Current local settings in the ignored `.env` file (values redacted):

```dotenv
SUPABASE_URL=https://<project-ref>.supabase.co
SUPABASE_CLIENT_KEY=YOUR_PUBLIC_PUBLISHABLE_KEY
SUPABASE_JWT_ALGORITHM=ES256
SUPABASE_JWT_AUDIENCE=authenticated
SUPABASE_JWT_SECRET=
```

The actual public key is saved locally; the placeholder above intentionally avoids duplicating it in documentation. Flutter does not automatically read `.env`. `.local/mobile-defines.json` contains only the two public Supabase values and the LAN API address. Do not pass the entire backend `.env` into Flutter.

## Starting the backend and phone application

The following are exact commands for this laptop. Do not recopy `.env.example` over the configured `.env`.

```powershell
Set-Location D:\octane
docker compose up -d --build
docker compose exec -T backend alembic upgrade head
Invoke-RestMethod http://localhost:8000/health
```

Expected readiness: `status=healthy`, `database_connected=true`, `postgis_available=true`. Swagger: `http://localhost:8000/api/v1/docs`.

Keep the phone and laptop on the same Wi-Fi. On the **phone browser**, open `http://<laptop-LAN-IP>:8000/health`; a JSON response establishes phone-to-laptop reachability. No `adb reverse` or permanent USB connection is required. If unreachable, confirm current laptop IPv4 with `ipconfig`, avoid guest/client-isolated Wi-Fi and check the Windows Firewall's inbound TCP 8000 permission on the private local network. Keep Docker/backend and the laptop awake. An IP change requires updating the mobile API address and rebuilding.

Connect a USB data cable for the first install. Enable Android **Developer options → USB debugging**, unlock the phone and accept its debugging authorization prompt. Replace `DEVICE_ID` in the commands below with the identifier shown by `adb devices -l`.

```powershell
& D:\Android\platform-tools\adb.exe devices -l
Set-Location D:\octane\mobile
flutter devices
flutter run -d DEVICE_ID --dart-define-from-file=../.local/mobile-defines.json
```

To build an installable debug APK and install it without keeping `flutter run` attached:

```powershell
Set-Location D:\octane\mobile
flutter build apk --debug --dart-define-from-file=../.local/mobile-defines.json
& D:\Android\platform-tools\adb.exe -s DEVICE_ID install -r D:\octane\mobile\build\app\outputs\flutter-apk\app-debug.apk
& D:\Android\platform-tools\adb.exe -s DEVICE_ID shell am start -n com.example.octane/.MainActivity
```

After installation, open Octane from its icon and disconnect USB. Backend requests use Wi-Fi. Debug HTTP is explicitly enabled only in the debug manifest. A phone Internet connection is also needed for Supabase and the map style/tiles.

If a new checkout needs a define file, create it under ignored `.local` using only public settings:

```powershell
Set-Location D:\octane
New-Item -ItemType Directory -Force .local | Out-Null
@{
  SUPABASE_URL = 'https://YOUR_PROJECT_REF.supabase.co'
  SUPABASE_CLIENT_KEY = 'sb_publishable_YOUR_PUBLIC_KEY'
  API_BASE_URL = 'http://YOUR_LAPTOP_WIFI_IP:8000/api/v1'
} | ConvertTo-Json | Set-Content -Encoding utf8 .local\mobile-defines.json
```

## Observed physical-device results

- **PASSED:** debug APK installed with `adb install -r` without clearing app data; MainActivity launched; user reached the nearby view on RMX2001/Android 11.
- **PASSED (user reported):** phone browser reached laptop Wi-Fi `/health`, showing healthy/database connected. The user then disconnected USB, closed and reopened Octane, and the saved profile remained available. This is user-observed session restoration and app use without USB; token refresh after expiry remains unverified.
- **PASSED (user reported):** app showed no nearby stations while the user was at home far from Nerul. Four seed stations are only in Nerul; an empty result beyond the default 5 km radius is expected. This does not verify a station report or GPS accuracy at Nerul.
- **PASSED (user reported):** Supabase login and local profile creation work in the installed app.
- **PASSED (user reported):** USB disconnected, Octane closed and reopened, and the profile remained available. This confirms session restoration across an app restart without USB; token refresh after expiry still needs verification.
- **PASSED (user screenshot):** map tiles render and a blue current-location marker is visible. The screenshot's empty station result is expected at the user's home, far outside the Nerul seed stations' default 5 km radius. The marker does not establish the report form's ≤35 m accuracy threshold.
- **NOT RUN:** permission-denial acceptance, name editing, logout/guest state, refreshed-token behavior, GPS accuracy at a station, camera/gallery, reporting and on-device photo upload/retry. Station reporting requires visiting the seeded coordinates in Nerul.
- **Seed coordinates for field testing:** Indian Oil Auto Care Centre, Sector 20 Nerul West, `19.03305, 73.01625`; BPCL LP Fuel Point, Nerul East, `19.02851, 73.01802`; HPCL Palm Beach Fuel Station, `19.04102, 73.02105`; Mahanagar Gas CNG station, `19.03603, 73.01201`. These are development seed entries, not verified live listings. The map remains centered on phone GPS and its default nearby radius is 5 km; do not spoof location for an availability report.
- **Next user step:** test Profile → Log out and confirm Login/Register is offered while public browsing remains available. At Nerul, perform the location, report and photo checks listed below. No password needs to be shared in chat.

## Manual acceptance checklist

Record PASSED/FAILED/BLOCKED for each observation, phone/Android version and brief evidence. All entries below are **NOT RUN** until observed, unless a later device-results entry explicitly records them.

| Check | Action and expected result |
|---|---|
| Startup | Launch from icon; no crash or endless loading |
| Wi-Fi backend without USB | Open phone health URL; disconnect USB and refresh stations successfully |
| Map | Streets, attribution and station markers render; pan/zoom and select a marker |
| GPS | Turn Location on; grant foreground precise access; refresh shows actual device location |
| Denied location | Deny permission; app explains the failure and remains usable; enable permission in system app settings and retry |
| Permanent denial | Block permission in system settings; app directs user to settings without repeated prompts |
| Disabled services | Turn Location off; observe actionable error; turn on and retry |
| Nearby stations | At Nerul, nearby seeded stations appear with sensible distances; seeded coordinates are sample data |
| Station selection | Open details; fuel labels/current availability/freshness and public evidence display |
| Registration | Profile → Register; use an accessible authorized email, display name and private password; no session before required confirmation |
| Confirmation | Receive email, open link on phone, return to app/login; also check callback handling |
| Invalid credentials | Wrong password produces an error and no signed-in state |
| Login/profile | Correct password signs in; Profile shows local email/name and default USER role; edit name and reopen |
| Session restore | Fully close/relaunch app without clearing data; same account restores and protected Profile loads |
| Refresh | Keep real session through token expiry, resume/reopen and load Profile; successful protected request establishes refreshed token use |
| Guest | Logout; public map/station/evidence still load; reporting prompts login |
| Report | At the station, GPS accuracy ≤35 m; choose an offered fuel/status; submit once and confirm updated current availability |
| Verification | Near station → VERIFIED or POSSIBLE based on effective distance; distant/poor GPS submission rejected with explanation |
| Duplicate guard | Same user/fuel/status/location repeated within five minutes → duplicate rejection; wait beyond window for a legitimate new report |
| Camera | Take/select a suitable public photo, preview, replace/remove; cancellation/denial does not crash |
| Gallery | Select JPEG/PNG/WebP; preview and submit; invalid/oversized file rejected |
| Evidence | Report saved first; photo uploads and reappears in public station evidence/detail |
| Upload retry | Interrupt connection during image upload; reconnect and retry image only; report count does not increase |
| Account boundary | Fail A's upload, logout and sign in B; A's pending retry is cleared. API upload/retry against A's report with B must return 403 |
| Logout | Profile returns to guest state; protected actions require login; no previous account profile/retry remains |
| Network failure | Disconnect Internet/backend; meaningful error and manual retry; reconnect without duplicate automatic report replay |

Do physical reporting checks at the sample station's actual coordinates in Nerul; do not bypass/spoof the GPS rule or change thresholds to make acceptance pass. At another location, empty nearby results or a distance rejection may be correct behavior.

## Remaining limitations and deferred work

- **Phase 10:** duplicate report guard is a SELECT followed by INSERT. Simultaneous matching submissions can both succeed. A response lost after a committed report cannot be safely retried using a report idempotency key because none exists yet. Sequential duplicate tests do not prove concurrency protection. No locking/idempotency architecture was introduced.
- **Phase 10:** photo retry is one account-scoped in-memory item; logout/account change clears it, process death loses it, and a later failed image can replace it. Durable retry/moderation remain later work.
- Current availability SQL view uses fixed default freshness windows (30 minutes / two hours / six hours); changing related backend environment variables does not rebuild that SQL view. Defaults are verified; custom freshness-window parity was not introduced in stabilization.
- Immediate revocation of self-contained access tokens, rate limiting, hosted storage and commercial infrastructure remain outside this student phase.
- Missing Windows/web Flutter tooling is irrelevant to Android acceptance. Native-library/compiler warnings are reported with build results if material.
- Four seeded stations are development examples, not verified live catalog data. Station creation, catalog endpoints, enhanced Nearby, history and OSM import remain Phases 6–9.

## Files created and modified in Phase 5.5

Created: this report; `backend/tests/test_profiles_postgis.py`; `mobile/test/location_service_test.dart`. Ignored local artifacts: configured `.env`, `.local/mobile-defines.json`, DB backup, migration-preservation script, build diagnostics.

Modified in this phase: `.gitignore`; `docker-compose.yml`; `backend/app/main.py`; `backend/app/api/v1/endpoints/health.py`; `backend/app/schemas/health.py`; `backend/app/services/profiles.py`; `backend/tests/test_health.py`; `backend/tests/test_auth.py`; `backend/tests/test_nearby_stations.py`; `backend/tests/test_availability_reports.py`; `backend/tests/test_image_endpoints.py`; `mobile/android/app/src/main/AndroidManifest.xml`; `mobile/lib/core/location/location_service.dart`; `mobile/test/widget_test.dart`; `README.md`; `mobile/README.md`; `PROJECT_CONTEXT.md`; `PROJECT_PROGRESS_AND_ROADMAP.md`; `PHASE_5_IMPLEMENTATION.md`.

The original working tree already contained extensive uncommitted Phase 5 implementation. Those files and edits remain intact; Git diff against HEAD therefore includes more than this stabilization phase.

## Completion estimate and Phase 6 recommendation

**Phase 5.5 is not complete until required real-account/device checks pass.** Automated/backend/database work is substantially verified; external/device acceptance remains. Completion is tracked by functional milestones, not a percentage derived from test counts. Phases 1–5 are implemented; Phases 6–11 remain to be implemented under the existing student scope.

**Recommendation: do not begin Phase 6 yet.** Complete the live Supabase and physical GPS → report → evidence checks, update this report with observed outcomes, and obtain the user's approval of the testing results.
