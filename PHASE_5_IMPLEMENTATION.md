# Phase 5 — Authentication and user management

Implemented on 2026-12-10 (Asia/Calcutta). Scope: Android student demonstration in Nerul, Navi Mumbai, within a nine-day development window. Local deployment is acceptable. Supabase provides Auth only; application data stays in PostgreSQL/PostGIS and evidence stays in the existing local storage adapter.

**Historical Phase 5 implementation record.** The verification counts and pending checks below describe the end of Phase 5. Current stabilization results, fixes, and outstanding external/device checks are recorded in [PHASE_5_5_TESTING_REPORT.md](PHASE_5_5_TESTING_REPORT.md).

## Implementation summary

- Official Supabase Flutter SDK (`supabase_flutter ^2.18.4`, resolved 2.18.4), email/password registration/login, email-confirmation messaging and Android callback, password visibility, validation, loading/error states and local logout.
- Riverpod authentication state uses SDK-persisted sessions and automatic refresh. Expiring tokens are refreshed before protected API requests. Auth stream errors have a handler.
- FastAPI verifies signature, expiration, issuer, audience, UUID subject and authenticated user role. Anonymous Auth identities and API-key roles cannot contribute. No shared reporter or development bypass remains in application code.
- Automatic local profiles map a unique Supabase subject to an independent local user ID. Display name/email are retained; default role is `USER`, regardless of client metadata. Existing user/report/station/image data is preserved.
- Current-profile retrieval and display-name updates; functional guest/account Profile screen with logout.
- Reports use the authenticated local user. Uploads and their idempotent retry require report ownership. Public station discovery, availability, evidence metadata and sanitized image bytes remain accessible to guests by explicit policy.
- Pending photos are tied to the originating account. Logout/account change clears retry state; open report forms close on identity change and recheck ownership after asynchronous operations. Requests never automatically replay a report or multipart upload after a 401.

## Implementation versus verification

| Area | Implemented in source | Verification / remaining configuration |
|---|---|---|
| JWT verification / permissions | Yes | Targeted tests use synthetic ES256, RS256 and HS256 tokens; no live Supabase token was used |
| Registration/login/logout UI | Yes | Focused tests use a fake auth controller; real credentials and dashboard configuration are required for end-to-end verification |
| Persistent sessions / token refresh | SDK integration | SDK dependency resolves and source analyzes; restart, real refresh and offline-device behavior require Phase 5.5 |
| Local profile mapping / ownership | Yes | Mocked-session profile and endpoint checks pass; unique constraint/concurrent first-login behavior needs a real migrated DB check |
| Database migration | Yes | Offline Alembic SQL generation succeeds; migration has **not** been applied to a running database in this task |
| Android email callback | Yes | Manifest and SDK callback configured in source; real email delivery and device callback unverified |
| Full map → GPS → report → evidence flow | Preserved and authenticated | Targeted owner/upload checks pass; PostGIS/device integration deferred |

## Files created and modified

Created:

- `backend/app/core/auth.py` — token verifier and bounded JWKS cache.
- `backend/app/services/profiles.py` — verified-subject profile resolution.
- `backend/app/schemas/profile.py`, `backend/app/api/v1/endpoints/profile.py` — current profile API.
- `backend/migrations/versions/20261210_01_supabase_profiles.py` — data-preserving identity migration.
- `backend/tests/test_auth.py` — focused token, profile, authorization and contribution-identity checks.
- `mobile/lib/features/auth/auth_controller.dart`, `auth_screen.dart` — SDK session state and login/registration UI.
- `mobile/lib/features/profile/profile_screen.dart` — account/guest Profile and name editor.
- `mobile/test/auth_test.dart`, `mobile/test/helpers/auth_fakes.dart` — focused auth checks and test-only identities.
- This implementation report.

Modified:

- `.env.example`, `docker-compose.yml`, backend `requirements.txt` and `pyproject.toml` — Auth configuration and aligned runtime dependencies.
- Backend `core/config.py`, `api/deps.py`, v1 router, report/image endpoints and `models/user.py` — verified identities and ownership.
- `backend/init-scripts/01-init-postgis.sql` — fresh databases use independent profiles.
- `backend/tests/test_image_endpoints.py`, `test_availability_reports.py` — existing feature fixtures use explicit test identities after removing the development reporter; integration cases remain deferred.
- Mobile `main.dart`, `app.dart`, `routing/app_router.dart`, `core/config/env_config.dart`, `core/network/api_client.dart`, `api_endpoints.dart` — bootstrap, routing, public-key configuration and protected networking.
- Mobile map controller/screen and station repository/report sheet/pending evidence provider — authenticated actions and account-scoped retries.
- `mobile/android/app/src/main/AndroidManifest.xml` — internet permission and Supabase confirmation callback.
- `mobile/pubspec.yaml`, `pubspec.lock` — official SDK dependency and resolved packages.
- `mobile/test/report_availability_sheet_test.dart` — adapt directly affected fake signatures/auth fixture; no unrelated test rewrite.
- `README.md`, `mobile/README.md`, `PROJECT_CONTEXT.md`, `PROJECT_PROGRESS_AND_ROADMAP.md` — setup and revised student scope/roadmap.

The pre-existing uncommitted debug Android manifest change is preserved. The two pre-existing untracked project documents retain their earlier contents as historical snapshots below the new authoritative updates. No commit was made.

## Architectural decisions

The FastAPI service continues to own all business data. Supabase handles passwords and sessions; passwords are never stored by Octane. The verified JWT `sub`, rather than an email or client-provided user ID, establishes identity. Supabase role/user metadata cannot grant local privileges.

ES256 is the default and RS256 is supported. The backend fetches public keys from `<SUPABASE_URL>/auth/v1/.well-known/jwks.json`, pins the configured algorithm and key type, and checks the configured issuer/audience. Keys are cached for ten minutes; an unknown key can prompt a refresh at most once per 30 seconds. Key-server outages fail closed with 503. JWKS rotation may therefore require up to the cache lifetime to take effect.

Legacy HS256 support is explicit: set the matching algorithm and a real backend JWT secret. There is no automatic symmetric/asymmetric fallback. Supabase recommends asymmetric keys; legacy shared-secret operation should be used only for a project that still requires it. See [Supabase JWT verification](https://supabase.com/docs/guides/auth/jwts) and [signing keys](https://supabase.com/docs/guides/auth/signing-keys).

Sanitized evidence is deliberately public community content, including report/station evidence lists and image-byte retrieval with the existing public cache. Responses omit profile email, display name and internal storage paths. Users should upload photos suitable for public viewing. A contributor can attach a photo only to their own report, including when a prior upload already exists. Advanced moderation/privacy workflows remain later work.

## Database changes and migration

Revision `20261210_01`, following `20260927_01`:

1. Drops only the local `users` foreign key to the mock `auth.users` table.
2. Adds nullable UUID `users.supabase_user_id` and a unique index.
3. Gives independent local IDs a UUID default.

Existing users keep their IDs, email, role and contribution links. Their Supabase mapping stays null. The historical mock table is left intact on upgrades; fresh databases do not need it. Old development contributions remain under their original identity and are not reassigned. They remain visible but no new account can claim their photo-upload rights.

Concurrent first requests use PostgreSQL `ON CONFLICT (supabase_user_id) DO NOTHING`, then read the winning profile. The existing unique email rule is retained. An email collision with another/historical profile returns 409 rather than linking accounts by email. Existing profile names remain locally editable; email is synchronized from verified claims. Missing display metadata falls back to the email local part.

Run the migration after the existing bootstrap schema is present. Alembic is not a full empty-database schema installer in this repository. The migration is forward-only: its downgrade stops rather than discarding identity mappings. Back up an existing database before applying it; rollback requires restoring that backup. No database or Docker volume was reset here.

## API changes

All paths below are under `/api/v1`.

| Endpoint | Policy / behavior |
|---|---|
| `GET /users/me` | Bearer access token; create/resolve and return current profile (`id`, `display_name`, `email`, `role`, `created_at`) |
| `PATCH /users/me` | Bearer access token; accepts only trimmed nonempty `display_name` up to 255 characters; rejects identity/email/role fields |
| `POST /reports/availability` | Bearer access token; local user comes exclusively from verified subject; existing validation/calculations retained |
| `POST /reports/{report_id}/images` | Bearer access token and report ownership; existing format validation, processing and one-image retry retained |
| `GET /stations/nearby` | Public, unchanged |
| `GET /stations/{station_id}/images`, `GET /reports/{report_id}/images`, `GET /images/{image_id}` | Public community evidence, unchanged read policy made explicit |

Missing/invalid/expired credentials return 401 with `WWW-Authenticate: Bearer`; another account's upload returns 403; missing report returns 404; profile email conflicts return 409; missing Auth configuration or unavailable signing service returns 503. Existing GPS/image/duplicate validation codes remain in place.

## Authentication workflow

1. A guest can launch the app, view the map, open stations and inspect availability/evidence.
2. Reporting opens login if needed. Successful login returns to the station's report action. The future Add route is protected, but station creation remains a placeholder.
3. Registration sends email, password and display-name metadata to Supabase directly. When no session is returned, the screen asks for confirmation and does not treat the user as authenticated. Android confirmation callbacks are handled by the SDK; returning manually to login is also supported. [Supabase signup behavior](https://supabase.com/docs/reference/dart/auth-signup).
4. The SDK persists/restores sessions and refreshes tokens automatically. Riverpod observes events/errors. Before a protected request, the client reads the latest token and shares an in-flight refresh if needed.
5. FastAPI validates the JWT and creates/resolves the local profile. Reports/images reference that local profile ID.
6. A 401 invalidates the matching current session without replaying the operation; a delayed 401 cannot sign out a newer token. Network failures keep normal manual retry behavior. Public requests carry no Bearer token.
7. Logout clears account UI and pending-photo state. Forms capture the originating account and generation, recheck after awaited operations, and close on identity changes. An already-dispatched request may still finish under its original account; it cannot be reattributed to a later account.

## Supabase dashboard setup

1. Create a development Supabase project. Keep the Octane database local; do not connect Octane's data models to Supabase Database or Storage.
2. Under **Authentication → Sign In / Providers → Email**, enable email/password login and allow new signups. Set the minimum password length to at least eight, matching the registration form. Stronger dashboard policies may require stronger passwords and are reported by the SDK.
3. Decide whether **Confirm email** is enabled. When enabled, ensure an accessible inbox and email delivery are available. The app supports both enabled and disabled confirmation. Default provider email quotas may limit repeated development signups; use a test inbox and configure SMTP only if needed.
4. Under **Authentication → URL Configuration → Redirect URLs**, add exactly `io.octane.app://auth-callback/`. Keep the default confirmation template's confirmation link. Confirm on the same Android app/device for automatic PKCE callback/session exchange; after confirming elsewhere, return to the app and log in with email/password.
5. Under project **Settings → API Keys**, copy the **publishable** key (preferred) or legacy **anon** key and the project URL. Dashboard labels may group the URL under project API/data settings. Never use `sb_secret_...` or a `service_role` JWT in Flutter. Client configuration refuses those key types.
6. Under **Authentication → Signing Keys**, inspect the active key. Set the backend algorithm to **ES256** or **RS256** as appropriate. A new key must be active, not merely standby. After changing algorithms, log out and log in to obtain a newly signed token.
7. Only for an existing legacy HS256 project: use the project's legacy JWT secret in the backend `.env`, set `SUPABASE_JWT_ALGORITHM=HS256`, and keep it out of mobile configuration. Service-role credentials are not required by any component.
8. Do not enable anonymous Auth as a substitute for guest browsing. Octane guests use public APIs; anonymous Auth sessions are rejected for contributions.

## Environment variables

| Variable | Where | Value / purpose |
|---|---|---|
| `SUPABASE_URL` | Backend `.env` and Flutter define | `https://<project-ref>.supabase.co` from the same project |
| `SUPABASE_CLIENT_KEY` | Flutter define | Publishable key or legacy anon key; not sent to FastAPI as identity |
| `SUPABASE_JWT_ALGORITHM` | Backend | `ES256` default, `RS256`, or explicit legacy `HS256` |
| `SUPABASE_JWT_AUDIENCE` | Backend | `authenticated` default |
| `SUPABASE_JWT_SECRET` | Backend only | Empty for asymmetric keys; real project JWT secret for HS256 only |
| `DATABASE_URL`, `SYNC_DATABASE_URL`, `POSTGRES_*` | Backend / Compose | Existing local PostgreSQL/PostGIS configuration |
| `API_BASE_URL` | Flutter define | Emulator: `http://10.0.2.2:8000/api/v1`; physical phone: reachable host address |
| `IMAGE_STORAGE_DIR`, existing image/GPS/freshness settings | Backend | Existing workflow configuration; unchanged semantics |

The backend reads the root `.env`, then a working-directory `.env` if present; process environment takes precedence. Compose passes the Auth settings explicitly. Flutter does **not** read the root `.env`; provide the public values with `--dart-define`. Debug Auth logging is disabled and no app code logs passwords/tokens.

## Run commands

From PowerShell in the repository root:

```powershell
Copy-Item .env.example .env  # first setup only; edit with your real values
docker compose up -d --build
docker compose exec backend alembic upgrade head
```

Do not recopy the template over an existing configured `.env`. Do not use `docker compose down -v` to apply this phase; that would remove application data.

Alternatively, keep only PostGIS in Docker and run the API on the host:

```powershell
docker compose up -d db
cd backend
python -m venv .venv  # first setup only
.\.venv\Scripts\python.exe -m pip install -r requirements.txt
.\.venv\Scripts\alembic.exe upgrade head
$env:IMAGE_STORAGE_DIR = Join-Path $env:LOCALAPPDATA 'Octane\uploads'
.\.venv\Scripts\uvicorn.exe app.main:app --reload --host 0.0.0.0 --port 8000
```

Then, in another terminal:

```powershell
cd D:\octane\mobile
flutter pub get
flutter run --dart-define=SUPABASE_URL=https://YOUR_PROJECT.supabase.co --dart-define=SUPABASE_CLIENT_KEY=YOUR_PUBLIC_CLIENT_KEY --dart-define=API_BASE_URL=http://10.0.2.2:8000/api/v1
```

For a physical phone, substitute the host's LAN address; debug builds permit HTTP using the existing user change. Swagger is at `http://localhost:8000/api/v1/docs`. Use a Supabase user access token through **Authorize** to exercise protected routes; never use a publishable key as a user token. Toolchain checked here: Python 3.12.14, Flutter 3.47.5 / Dart 3.13.4. The existing dependency lockfile already required Flutter >=3.44 / Dart >=3.12 before Phase 5.

## Targeted backend verification

Executed from `backend`:

```powershell
.\.venv\Scripts\python.exe -m pytest tests/test_auth.py tests/test_image_endpoints.py -q -k "not postgis" -p no:cacheprovider
.\.venv\Scripts\python.exe -m compileall -q app migrations
.\.venv\Scripts\python.exe -m alembic upgrade head --sql
```

Result: **30 passed, 1 PostGIS integration case deselected**. Tests cover signature/required claims/issuer/audience/expiry/algorithm pinning, key-cache refresh/outage, default user role, profile preservation/conflicts and field restrictions, missing/invalid credentials, report identity despite a spoofed client user ID, cross-user image rejection, upload retry, validation/storage cleanup and public reads. Profile/endpoint tests use fake sessions; these results do not prove a real PostgreSQL transaction or live Supabase flow.

Python compilation and offline Alembic SQL generation passed. `docker compose config -q` passed with the pre-existing obsolete `version` warning. `git diff --check` passed. The first pytest invocation emitted a cache-directory permission warning; the final invocation disabled the optional cache provider and passed without it.

## Targeted Flutter verification

Executed from `mobile`:

```powershell
flutter analyze --no-pub lib test/auth_test.dart test/helpers/auth_fakes.dart test/report_availability_sheet_test.dart
flutter test --no-pub test/auth_test.dart
```

Focused analysis: **no issues found**. Focused Auth tests: **7 passed** (public-key restrictions, latest token/public headers, guest/account-switch rejection, one-shot 401 behavior, pending-state clearing, login validation/return and confirmation-required registration). The existing `photo retry does not submit a second availability report` widget case also passed when selected with `flutter test --no-pub test/report_availability_sheet_test.dart --plain-name "photo retry does not submit a second availability report"`. Auth UI/network tests use a fake controller/Dio interceptor; they do not prove live SDK login/refresh or a real Android callback.

Full widget-suite, APK and device testing remain deferred. The existing `mobile/test/widget_test.dart` still references nonexistent `MyApp`; initial repository-wide analysis exposed that pre-existing error. That unrelated counter-template test is intentionally left for Phase 5.5.

## Known issues, limitations and blockers

- A real Supabase project URL/client key, matching active signing configuration and email callback allowlist are required. No real credentials or dashboard configuration were supplied or used. End-to-end registration, email delivery, restart persistence, token refresh and logout remain unverified against Supabase.
- The local migration is supplied but not applied here. Check profile uniqueness and data preservation on a backed-up database during Phase 5.5.
- SDK-managed session storage is used; no custom session service or app password storage was added. Logout revokes the local session/refresh token where reachable; self-contained access tokens can remain valid until expiry. Immediate token revocation/remote session administration is outside this student phase.
- Evidence is public, not private account media. Local files and single in-memory photo retries remain; logout intentionally drops pending local retry references. Report history stays on the server.
- One pending photo slot can be replaced by a later failed upload; process death loses pending state. Persistent retry belongs to Phase 10.
- Existing duplicate-report check is a check-then-insert operation, not a concurrency/idempotency guarantee. A lost report response can require manual inspection; do not auto-replay submissions.
- Existing seed stations are demonstration data, not verified live operational information. The default map/search is centered on Nerul; a strict server geofence is not added in Phase 5. Nerul-only OSM import belongs to Phase 9.
- Existing main Android manifest does not declare fine/coarse location permissions; permission/GPS behavior must be audited in Phase 5.5. Existing health readiness and counter-widget test issues also remain for that phase.
- No station creation/catalog/filter/history/moderation feature, iOS work, cloud deployment, load testing, complete backend suite or comprehensive PostGIS testing was started.

## Phase 5.5 checklist (deferred; begin only on instruction)

1. Fix the stale `MyApp` counter test, run full Flutter analysis/widget tests, then build/install an Android debug APK.
2. Back up local data; test upgrade from Phase 4 and a clean bootstrap plus both Alembic revisions. Compare station/report/image counts and old owner IDs before/after; verify old mock users remain intact.
3. Configure a real Supabase project. Test signup with confirmation on/off, password mismatch/weak-password/duplicate-user responses, email link on same and different devices, wrong credentials and cancelled login.
4. Verify guest startup/discovery/evidence access without Auth configuration. Confirm every contribution/account endpoint rejects missing, malformed, expired, wrong-issuer, wrong-audience, anonymous and API-key tokens.
5. Concurrently issue first-auth requests and verify exactly one profile per subject; confirm email collisions do not claim existing profiles, metadata cannot grant roles, profile edits persist and forbidden fields fail.
6. Use two accounts: submit separate reports; confirm ownership and per-user duplicate behavior; reject cross-account image uploads both before and after an image exists. Check owner upload-only retry after a lost response returns the existing image.
7. Restart the app with a valid/expired session; test automatic/explicit refresh online/offline, delayed 401 from an old token, logout during GPS acquisition/upload, and switching accounts with pending evidence/profile requests.
8. Run existing backend suites against a disposable PostGIS DB. Recheck GPS accuracy, distance thresholds, nearby search, offering validation, freshness/current availability and invalid/oversized image processing.
9. On Android verify map/OSM attribution/markers, location permissions, station sheet, login return to reporting, camera/gallery/permission denial, network interruption and retry without a second report. Check layout with keyboard and small screens.
10. Record actual results and blockers before approving Phase 6. This implementation stops at Phase 5.
