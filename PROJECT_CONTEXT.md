# Phase 15.2 · Production coverage live · 16 December 2026

[Deployment, verification, field workflow and rollback](docs/PHASE_15_2_PRODUCTION_EXPANSION_REPORT.md). Production has 11 active stations and one preserved inactive record. Sanpada added three and Seawoods two. Render runs 2743734 with expanded latitude 19.009–19.0685. GitHub implementation d01f75b. Supabase remains at 20261215_07 with one active administrator. Both production dry runs passed, with zero writes proposed on replay. The existing production APK loaded 11 stations on RMX2001 over Wi-Fi with the local backend stopped. Admin editing and offering controls opened. The five new stations require physical verification and admin product assignment before reporting. Cellular and field submissions remain untested. This supersedes earlier release and approval notes.

# Phase 15.1 · Local geographical expansion · 16 December 2026

[Expansion report and production procedure](docs/PHASE_15_1_GEOGRAPHICAL_EXPANSION_REPORT.md). Development now has 13 stations. Sanpada added three and Seawoods added two, with two more already present. The five new OSM sites have no confirmed products or reports. Browse with filters cleared. Verify on site and add confirmed offerings through administration before reporting. Repeat apply made no changes. Phase 15 remains live with the old scope. Production needs approval for a backed-up, insert-only update and Render scope configuration. No migration or new APK required.

# Phase 15 production release · 16 December 2026

[Deployment and recovery report](docs/PHASE_15_PRODUCTION_DEPLOYMENT_REPORT.md). This status supersedes the historical checkpoints below. GitHub main release 2743734 is live on Render at https://octane-nerul.onrender.com/api/v1. Supabase is at 20261215_07 after encrypted backup and isolated restore. Live reads and health passed with the development stack subsequently stopped and cloud readiness reconfirmed. All three profiles retain their original roles. Production has no administrator yet. An explicit owner-approved grant is needed for dashboard access.

Signed Android 0.2.0+11 is at D:/octane/output/Octane-Production-Phase15.apk. The original production certificate and package match. No phone was attached. Installation, existing-account access, Wi-Fi and cellular checks, favourites, privileged UI, genuine in-range reporting, camera and navigation remain unverified on this release.

# Octane · Phase 14.5 local review · 16 December 2026

See [Phase 14.5 implementation, Android runbook and future release steps](docs/PHASE_14_5_IMPLEMENTATION_REPORT.md). This supersedes the Phase 14 database and device status below. Local Docker development and test PostGIS are at 20261215_07. The USB-only Octane Local 14.5 debug build is installed separately on RMX2001. Keep the private .local/phone14 overlay, local auth and loopback reverse connection together. Existing cloud deployment is unchanged. Manual acceptance and explicit authorization are required before any commit, push or deployment.

FastAPI authorizes the operative database role on each request. ADMIN updates support remote batches with reason, explicit duplicate permission, receipts and optional genuine location/photo. They enter the existing availability view. Administrative confirmations stay in the audit trail outside community totals. The dashboard manages station metadata, offered products, reversible visibility, user suspension, evidence and audit searches. Role changes stay in the trusted CLI. The Flutter override preference controls workflow only. Map sheet, discovery filters, appearance, station and report interfaces reuse the existing architecture. Backend tests passed 370, Flutter tests passed 147 and analysis was clean. Local review build 10 includes improved marker density, cached favourites, audit details and profile recovery after reconnecting. Additional development API checks restored the moderated report, evidence, station and test account. Local device captures are private under .local/phone14/Review-14.5. Device checks covered remote submission, separate self-confirmation, ordinary out-of-range rejection, station lookup, map pins, appearance and layout. The map can browse the Nerul catalog independently of its optional GPS fix. A successful in-range community field submission remains outstanding.

# Octane · Phase 14 local implementation · 15 December 2026

Implemented discovery settings, favourites, navigation, filtering and sorting, clustered viewport discovery, foreground location adjustments, bounded Drift reads, safe networking, image previews, confirmations and atomic multi-fuel reports. See [Phase 14 implementation and field checks](docs/PHASE_14_IMPLEMENTATION_REPORT.md). The rollout remains pending. Only the isolated test database was migrated to `20261215_06`. Production and development databases still need separate backup and upgrade planning. Drift v2 upgrades automatically. Existing backend tests passed (370), as did the isolated new API smoke check. Final Flutter analysis was clean, 147 Flutter tests passed and the Android debug APK built. No Android device was detected. Physical verification and end-to-end acceptance are outstanding. No commit, push or deployment.

# Octane · Phase 13A frontend checkpoint · 15 December 2026

The Flutter UI now follows the device theme, uses locally bundled Public Sans and shares Material 3 styling across the existing routes. Map markers distinguish station trust separately from individual fuel reports. Nearby retains search and catalog filters. Station previews, details, reporting, profile, authentication and contribution flows use the updated components. See the [Phase 13A report and rendered widget previews](docs/PHASE_13A_UI_UX_REPORT.md).

Flutter analysis is clean, 147 tests passed and the debug APK built. No Android device was attached. Native map interaction, GPS, camera, authenticated uploads and field acceptance remain pending. The backend, database, deployment configuration, API and business rules are unchanged. No later phase was started. Earlier implementation and deployment history follows.

---

# Octane · Phase 11 deployment checkpoint · 12 December 2026

This checkpoint supersedes the historical status below. [Phase 10.5A](PHASE_10_5A_ACCEPTANCE_REPORT.md) passed 43 local cases. Phase 11 local work reached revision `20261212_05`. 370 backend tests passed including 206 PostGIS and 15 concurrency cases. Flutter passed 141 tests, clean analysis and a debug build. Supabase now holds the four approved Nerul OSM stations. Render Free is live from commit 1adc263. The recorded overall ten-workstream score stays at 77% until integration and acceptance support a change.

Start local services with `docker compose up -d --build` and check `http://localhost:8000/ready`. For older volumes back up and apply Alembic first. Local filesystem storage remains available. The release configuration uses Flutter → Render FastAPI over HTTPS → Supabase PostgreSQL/PostGIS and a private photo bucket. [Render readiness](https://octane-nerul.onrender.com/ready) is live. Supabase email confirmation is disabled. Treat email ownership as unverified. Never use email to grant an administrator role.

See [implementation and limitations](PHASE_11_IMPLEMENTATION.md), [deployment and signing](DEPLOYMENT_GUIDE.md), [manual backups](BACKUP_AND_RECOVERY_GUIDE.md) and [consolidated acceptance](PHASE_12_TESTING_PLAN.md). After authorized deployment, 10.5B covers 39 Android cases and 10.5C covers 13 Nerul field cases, followed by Phase 12. No device or field credit added.

---

# Octane — Current context after Phase 10

Updated **2026-12-10 (Asia/Calcutta)**. This section supersedes historical handoffs below. The user authorized Phase 10 despite pending physical acceptance from Phases 5.5–9. Phase 10 implementation, regressions, database upgrades and documentation are complete. **Stop before executing Phase 10.5 or deploying.**

Report and community station writes now support optional user/operation-scoped UUID `Idempotency-Key` receipts, exact validated-payload fingerprints and atomic contribution/receipt commits. Flutter retains the dispatched GPS/payload/key on ambiguous failure. PostgreSQL transaction locks protect report duplicates and serialize community creation with OSM planning/catalog changes. Existing GPS ≤35 m, effective-distance verification, five-minute matching duplicates, station scope/strong/possible matching and freshness policy are preserved.

Failed evidence uses an account-specific Drift queue (local schema **1**) and durable app-controlled image copies; Profile → Pending uploads supports manual retry/discard and safe permanent/missing-file states. Logout hides private state while preserving original-account recovery. The backend retains one image per report and serializes upload/parent moderation. General offline report submission and background uploading remain outside scope. App termination before a saved report ID/key is recovered, and filesystem/SQL crash windows, remain documented limitations.

Trusted database `ADMIN` authorization reuses verified Supabase identity. A local CLI explicitly grants/revokes a selected existing linked account with audit; **no real account was promoted**. Flutter Profile exposes review only from the backend role. Reversible station verification, catalog offering add/disable/reactivate, authenticated pending fuel suggestions, report/photo hide/restore, private review images and audit history are implemented. Public history/counts/direct image bytes enforce moderation. The authoritative availability view filters eligible visible reports before ranking, falling back to an older eligible report or UNKNOWN. Private histories retain safe status/reason and submitted totals.

**Final verification: 347 backend passed, including 192 real PostgreSQL/PostGIS cases; 9 dedicated independent-session concurrency cases passed; 134 Flutter passed; zero Flutter analysis issues; dependency resolution and Android debug APK build passed.** PostGIS/concurrency are subsets, not extra backend totals. Existing live development checks passed **38** public/auth-rejection groups and **28** OSM groups. **15** additional authenticated/admin real HTTP groups passed on a temporary isolated server/database with synthetic JWTs and explicit test-only CLI grant/revoke. This is not live Supabase or physical administrator acceptance.

Alembic **`20261210_04`** is applied to development, the isolated test DB, a fresh DB and a populated historical clone. Backup: ignored `.local/backups/phase10-before.sql`. Original-column fingerprints/ownership/provenance are unchanged: **1 user / 8 stations / 9 fuels / 13 offerings / 0 reports / 0 items / 0 images / 4 OSM identities**. New receipt/suggestion/audit tables are empty in development. The view change is intentional. The saved real OSM dry run/repeated apply found four unchanged and zero inserts/updates/associations. No fabricated stock/fuel/photo, automatic trust change, data reset, dependency/configuration change or commit.

Source **100%**, Phase 10 including pending physical acceptance **95%**, overall **77%** (7.70/10). Changed workstreams: authentication/profile 0.85→0.90, availability 0.65→0.80, photographs 0.65→0.80, moderation 0→0.80; other Phase 9 scores unchanged. These credit delivered capabilities, not test-count growth or unperformed device/cloud acceptance. See [Phase 10 report](PHASE_10_IMPLEMENTATION.md) for contracts, exact commands, provisioning, retention, security and limitations.

The [Phase 10.5 consolidated plan](PHASE_10_5_TESTING_PLAN.md) is prepared with **95 NOT RUN cases**. It must cover all Phases 1–10 and be reviewed before **Phase 11 zero-cost cloud deployment**, followed by **Phase 12 final deployed acceptance and standalone APK**. Phase 10.5 can begin when authorized; it has not begun. Physical GPS/camera/gallery/restart/queue/account/session/admin and Nerul station/fuel acceptance remain pending, alongside the preserved [physical checklist](NERUL_PHYSICAL_ACCEPTANCE_CHECKLIST.md).

---

# Historical context after Phase 9 — superseded above

Updated **2026-12-10 (Asia/Calcutta)**. This section is authoritative. Phase 9 was explicitly authorized with Phases 5.5–8 physical acceptance pending. Phase 9 source, real retrieval/import, migration verification, regressions and documentation are complete. **Stop before Phase 10.**

The local administrative OSM importer supports bounded nodes/ways/relations, offline snapshots, read-only dry runs, explicit local-target apply, conservative PostGIS duplicate planning, stable external identity/provenance and JSON/Markdown reports. No mobile/public import endpoint or schedule exists. Existing UUIDs, ownership, station trust, report/evidence relationships, fuel decisions and current-availability semantics are protected. Later OSM changes update selected provenance and eligible additive fuel associations only; they never delete records, overwrite station fields or infer stock/verification.

The configured approximate Nerul rectangle remains latitude **19.015–19.055**, longitude **72.995–73.035**; it is not an administrative boundary. One real Overpass request succeeded on **2026-12-10 20:46:54 IST**, returning **4 ways / 4 valid candidates**. The reviewed dry run found **0 duplicate candidates/conflicts**. Authorized safe apply inserted **4 stations and 1 CNG association**. **3 imports have unknown offerings.** Repeat apply returned **4 unchanged / 0 inserts / 0 updates / 0 new associations**; source-row hashes also remained stable.

Development now contains **1 user / 8 stations / 9 catalog fuels / 13 offerings / 0 reports / 0 items / 0 images / 4 OSM identities**. All original rows and the availability-view definition were preserved by fingerprints. Existing seed examples/UUIDs/historical verified flags remain unchanged; all four physical seed identities remain unresolved. New OSM rows have `source=OSM`, `is_verified=false`, existing unverified status `COMMUNITY_ADDED`, null creator and no fabricated report/evidence. Station presence is not proof of operation or stock.

Additive Alembic **`20261210_03`** adds only `osm_station_sources` keyed by element type+ID, with station UUID FK, version/modification/import time and selected tags. Backup: ignored `.local/backups/phase9-before.sql`. Migration passed on the isolated test DB, historical-data clone (including report/item/image relationships) and development. No volume/database reset, dependency/credential change or commit. Two optional defaulted settings, `OSM_OVERPASS_ENDPOINT` and `OSM_USER_AGENT`, are documented in `.env.example`; existing configured files remain unchanged.

Flutter retains its existing repository/catalog/map/history/report architecture. Details/map preview display OpenStreetMap source and unverified trust; empty offerings are explained and reporting disabled, with unchanged backend unoffered-fuel rejection. Empty optional metadata is safe. Visible database attribution/ODbL information supplements native map/provider attribution without changing the tile provider. OSM data licensing/public adapted-database obligations and the shared Overpass usage policy are documented; no definitive legal-compliance claim is made.

**Final checks: 298 backend passed, including 144 real PostgreSQL/PostGIS cases; 98 Flutter passed; zero Flutter analysis issues; dependency resolution and Android debug build passed; 38 existing and 28 Phase 9 read-only live API checks passed.** PostGIS is included in the backend total; live groups overlap. APK: `mobile/build/app/outputs/flutter-apk/app-debug.apk` (227,633,781 bytes), built but not installed/tested physically in Phase 9. Synthetic fixture/JWT/widget evidence is separate from Android/field acceptance.

See [PHASE_9_IMPLEMENTATION.md](PHASE_9_IMPLEMENTATION.md), [real import report](OSM_NERUL_IMPORT_REPORT.md) and [consolidated physical acceptance checklist](NERUL_PHYSICAL_ACCEPTANCE_CHECKLIST.md). Raw response/JSON reports are local ignored artifacts under `backend/data/osm`; synthetic fixtures and human implementation/import reports are intended for later source review. Source **100%**, Phase 9 including pending field acceptance **95%**; overall **66%** (6.55/10 = 65.5%, rounded; justified changes in report §34). Phase 10 engineering prerequisites are available; no Phase 10 work was begun. **Next checkpoint: the user's actual Nerul device/field exercise**, with all pending checks still pending.

---

# Historical context after Phase 8 — superseded above

Updated **2026-12-10 (Asia/Calcutta)**. This section is authoritative. The user conditionally authorized Phase 8 while outstanding Phase 5.5/6/7 physical-device acceptance remains pending. Phase 8 implementation, regression verification and documentation are complete; stop before Phase 9.

Public dedicated Details (`/stations/:stationId`) now shows station identity/address/source/trust, every offered fuel with last reported state and the server freshness policy, report/evidence counts, fuel-filtered paginated history and photographic previews. A complete bounded gallery has upload/report timestamps, all fuel items, image loading/error/retry and full-screen pinch zoom. Map previews and Nearby retain their existing workflows and open dedicated Details. Details and contributed stations reuse the existing selected-station map handoff. Details requires neither login nor location permission to read.

New public APIs: `GET /api/v1/stations/{id}`, `/{id}/reports`, `/{id}/evidence`. New protected APIs: `GET /api/v1/users/me/stats`, `/me/reports`, `/me/stations`, `/me/evidence`. Existing profile/name/session/logout functions are retained. Profile adds contribution cards and three personal history actions. Ownership comes exclusively from the verified JWT/local profile. Public fields exclude contributor identity/GPS/storage data; MISMATCH/ineligible reports and images are hidden. Private endpoints use no-store headers; account-keyed Riverpod subscriptions and generation guards clear/hide private state on logout/switch and reject obsolete results, including in an owned photo viewer.

History uses bounded offset pages (default 20, max 100; offset max 100000) with timestamp/UUID descending order and `has_more`. New contributions can shift offset pages; client duplicate suppression and refresh handle this limited-dataset tradeoff. Details initially loads five reports and three photo metadata records. Offered-fuel/current-state reads share the extracted Phase 7 query and existing SQL view/eligibility join. FRESH ≤30 min, RECENT ≤2 h, AGING ≤6 h, then STALE remain authoritative backend settings. All GPS, effective-distance, duplicate, image normalization, ownership and in-memory photo retry rules remain intact. Existing contribution revisions now refresh Details, histories, galleries and own counts as well as discovery.

**Current verification: 234 backend tests passed, including 125 real PostgreSQL/PostGIS cases; 93 Flutter tests passed; zero Flutter analysis errors/warnings/info; dependency resolution, Android debug build and 22 read-only live API checks passed.** The database subset is included in the backend total. No Phase 8 physical tests or APK install were performed. Synthetic JWTs, decoded image fixtures and native-service doubles are not device acceptance.

**No Phase 8 migration, dependency, credential or environment configuration change.** Revision remains `20261210_02`. Final regression-window full-row fingerprints matched for all seven business tables: 1 user / 4 stations / 9 fuels / 12 offerings / 0 reports / 0 items / 0 images. Existing uncommitted Phase 6/7 work and historical reports are preserved. No data reset or commit occurred.

See [PHASE_8_IMPLEMENTATION.md](PHASE_8_IMPLEMENTATION.md) for contracts, privacy, exact commands, results, limitations and the combined physical checklist. Phase 8 source implementation **100%**; phase estimate including pending device acceptance **95%**. Overall **65%** (6.45/10 = 64.5%, rounded), with justified increases only for profile/dashboard, report history, contributed-station history and photo gallery/history. Moderation and deployment remain zero. Phase 9 engineering prerequisites are available for subsequent conditional development; Phase 9 has not begun.

---

# Historical context after Phase 7 — superseded above

Updated **2026-12-10 (Asia/Calcutta)**. This Phase 7 section is authoritative; previous handoffs below remain historical. The latest user instruction conditionally authorized Phase 7 while Phase 5.5/6 physical acceptance remains pending. Stop before Phase 8.

The public Nearby tab now provides 350 ms debounced name/operator/address/city search, dynamic ANY fuel selection, fuel-correlated availability filters, verified/unverified filters, configurable radius, stable nearest-first distance sorting, relative report ages, manual refresh and retained results/error recovery. Guests need no login. Existing station details, reporting and photo evidence are reused. View on map preserves station identity/data, centers the camera and highlights/selects the marker without a station lookup. Nearby filters persist; map manual refresh retains its separate default-query behavior.

`GET /api/v1/stations/nearby` retains legacy coordinates/radius/fuel_type_id and adds `q`, repeated `fuel_type_ids`, availability STALE, `verification`, `sort=distance`, and bounded `limit` (default 100, max 200). It returns address/locality, UTC evaluation time, freshness/radius policy and has_more. All filters precede SQL limits; geography/GiST and batch availability reads are reused. `GET /fuel-types` additionally returns discovery policy. Default radius remains 5 km, maximum 50 km; discovery stays inside the existing approximate Nerul rectangle, independent of caller radius.

Existing freshness windows are preserved: FRESH ≤30 minutes, RECENT ≤2 hours, AGING ≤6 hours, STALE afterward. Fresh state filters require FRESH for the same selected fuel; offered products never establish availability. Missing/ineligible reports remain UNKNOWN; future report times cannot establish freshness. Station trust, report geographic verification and freshness remain separate. All GPS/report/photo/auth/contribution thresholds are unchanged.

Current verification: **190 backend tests pass, including 89 real PostgreSQL/PostGIS cases; 61 Flutter tests pass; Flutter analysis has zero issues; dependency resolution and Android debug APK compilation pass**. APK: `mobile/build/app/outputs/flutter-apk/app-debug.apk` (227,601,393 bytes). No Phase 7 device acceptance was performed. There is **no Phase 7 migration**; development revision remains `20261210_02` and counts remain 1 user/4 stations/9 fuels/12 offerings/0 reports/items/images. No configured secrets or dependencies changed, no development data was reset and no commit was made.

See [PHASE_7_IMPLEMENTATION.md](PHASE_7_IMPLEMENTATION.md) for contracts, exact commands, current/previous results, limitations and combined Android checklist. Phase 7 source implementation **100%**, phase estimate including pending physical acceptance **95%**; overall workstream estimate **59%** (58.5% before rounding). Phase 8 is eligible for subsequent conditional development authorization; it has not been started. Pending Phase 5.5/6 physical checks remain pending.

---

# Historical context after Phase 6 — superseded above

Updated **2026-12-10 (Asia/Calcutta)**. This section is authoritative. The earlier handoff is preserved below as historical context; its implementation status, shared-reporter descriptions and unresolved scope/provider questions are superseded here.

## Phase 6 outcome

The user's Phase 6 instruction explicitly authorized development despite outstanding field acceptance. **Phase 5.5 is conditionally complete for development progression, with physical-device acceptance pending.** Its historical 76-backend/16-Flutter results and pending GPS/report/photo/permissions/logout/callback/refresh checks remain recorded in the unchanged Phase 5.5 reports.

Phase 6 now implements public `GET /api/v1/fuel-types`, public `GET /api/v1/stations/duplicates`, authenticated `POST /api/v1/stations`, and a functional Android Add tab. Community stations are atomically stored with offered fuels, backend-derived local ownership, `source=COMMUNITY`, `is_verified=false`, and existing unverified status `COMMUNITY_ADDED`. They immediately appear in guest nearby discovery, with UNKNOWN fuel availability until reported. The map distinguishes unverified markers and labels station trust explicitly.

Separate configurable station defaults: GPS accuracy ≤35 m; PostGIS effective reporter distance ≤150 m; development rectangle latitude 19.015–19.055 / longitude 72.995–73.035. This approximate rectangle is **not an administrative Nerul boundary**. Candidates within 30 m are strong and through 100 m require review. Matching normalized name and operator within 30 m blocks obvious duplication; other nearby candidates require explicit distinct-station confirmation. Existing report thresholds/duplicate/photo rules are unchanged. Concurrent-create races and comprehensive idempotency remain deferred.

Revision `20261210_02` adds only station source/provenance. It was applied to the backed-up development DB, a fresh isolated test DB and a historical-data clone; existing row hashes and relationships were preserved. Four historical seed verification flags were retained, not newly established by fieldwork; fresh seed SQL inserts unverified SEED examples. Existing geography/GiST infrastructure is reused.

Latest automatic verification: **130 backend tests pass, including 46 real PostgreSQL/PostGIS cases; 34 Flutter tests pass; Flutter analysis has zero issues; dependencies resolve; Android debug APK builds** (227,568,339 bytes). Public local HTTP health/catalog/nearby smoke checks pass. Native Add map/GPS behavior and all new station field acceptance remain unverified. Tests use synthetic JWTs and native-service doubles; they do not prove physical operation.

See [PHASE_6_IMPLEMENTATION.md](PHASE_6_IMPLEMENTATION.md) for contracts, migration evidence, exact commands, configuration, limitations and manual checks. Phase 6 completion estimate **95%** (scoped source 100%, physical acceptance pending); overall project **57%** under the existing workstream method. Phase 7 development is eligible but has not been started. No commit was made.

## Confirmed scope

- **Android student project**, nine-day development window, focused on **Nerul, Navi Mumbai, Maharashtra, India**. Development and Phase 5.5 testing are local; the revised overall project scope includes a free cloud deployment. No iOS work.
- Keep Flutter, Riverpod, GoRouter, Dio, MapLibre/OpenStreetMap, FastAPI, SQLAlchemy, PostgreSQL/PostGIS and Docker Compose.
- **Supabase Auth only**; application data and local photo storage stay outside Supabase.
- Guests browse stations, availability and public evidence. Contributions/account functions require login. Community stations remain unverified until reviewed.
- Phase 6 implementation/regression work is complete under explicit user authorization. Phase 5.5 and Phase 6 field acceptance remain pending; filters/history/OSM/moderation remain later work. Stop before Phase 7 implementation.

## Phase 5 changes

FastAPI now validates Supabase JWT signature, expiry, issuer, audience and UUID subject with the configured ES256/RS256 JWKS or explicit legacy HS256 secret. Only authenticated non-anonymous identities contribute. `get_current_user` resolves a local profile; API keys and client-provided user IDs do not establish identity. No shared reporter or development bypass remains in application code.

Independent `users.id` UUIDs map through unique nullable `supabase_user_id`. First protected access creates a nonprivileged `USER` profile with verified email/display metadata. Concurrent inserts use a unique index/upsert; email conflicts return 409 instead of claiming profiles. Passwords stay in Supabase and metadata cannot grant roles. Old profile IDs and contribution links are preserved without assigning old reports to new accounts.

New APIs: `GET /api/v1/users/me` and `PATCH /api/v1/users/me` (only `display_name`). Reports reference the authenticated local user. Photo uploads and idempotent retries require report ownership. Discovery, availability and sanitized community evidence reads remain public; evidence responses omit profile email/name. Existing GPS/distance/duplicate/freshness/image rules remain, with a per-user report guard.

Flutter uses official `supabase_flutter ^2.18.4`, SDK persistence/refresh, Riverpod auth state, login/registration forms, confirmation messaging/Android callback and a basic Profile/name editor/logout. Dio obtains the latest token for protected requests without replaying writes. Guest reporting opens login and resumes the station action. The Phase 5 `/add` placeholder has been replaced by Phase 6's guest prompt and authenticated contribution form.

Pending photos remain one in-memory item scoped to the original account. Logout/account change clears retries/account state and closes report forms. Checks after asynchronous work prevent dispatching old contributions under a later account. Already-dispatched requests can finish under the original identity. Durable retry remains Phase 10.

## Setup and verification

- Migration `20261210_01` follows `20260927_01`, removes only the local mock Auth foreign key, adds the unique identity mapping and defaults local IDs to UUIDs. All old data/relationships and any historical mock table remain. Fresh SQL requires no mock Auth table. Migration is forward-only: back up before applying.
- Backend reads root `.env`, optional working-directory `.env`, then process overrides. Compose loads optional root `.env` and overrides database URLs for its `db` service. Empty Auth config disables protected operations while permitting guests.
- Set the project URL, matching signing algorithm and audience `authenticated`. Only legacy HS256 needs a backend JWT secret. No service-role key is needed.
- Flutter takes public `SUPABASE_URL`/`SUPABASE_CLIENT_KEY` defines and rejects secret/service-role key formats. Allow `io.octane.app://auth-callback/` in Supabase Redirect URLs.
- Phase 5.5: **76 backend tests passed with no skips** in the rebuilt Docker backend, including **16 real PostgreSQL/PostGIS cases**. JWTs in automated tests are synthetic. Complete Flutter analysis is clean and **16 Flutter tests pass**, including mocked location permission scenarios.
- Existing development data was backed up under ignored `.local/backups/`; migration `20261210_01` was applied without resetting volumes. Four stations and all original row counts were preserved. A restored legacy clone also preserved historical user IDs, roles and station/report/image relationships. Eight concurrent first accesses created one profile.
- Foreground Android fine/coarse permissions added; GPS waits are bounded. Replaced the stale counter test with an Octane guest/profile test. Both health routes check PostgreSQL/PostGIS by default and return HTTP 503 on failure; explicit liveness returns `alive`.
- The user created a free Supabase project; URL/public client key are configured locally, ES256 JWKS and email settings respond successfully. The user reports successful Android login/profile creation and profile restoration after closing/reopening Octane without USB. Token refresh after expiry, logout/guest, email callback evidence, and physical GPS/report/photo acceptance remain distinct checks. No nearby stations at home beyond Nerul is expected because only four local seeds exist there and discovery is limited to 5 km.
- Sequential duplicate guarding is tested; simultaneous equivalent report submissions can still both pass. Comprehensive concurrency protection/report idempotency is explicitly deferred to Phase 10.
- A repeated DB run exposed an intermittent same-account profile/email-index race; rollback/reselect now recovers only the same verified subject/email. The 76-test suite and eight extra concurrent first-access rounds pass. Android debug APK build/merged manifest/install passed on RMX2001 (Android 11); user confirmed phone Wi-Fi health, successful login/profile creation/session restoration, and expected empty nearby results at home far from Nerul. Logout/guest state, token refresh and physical station acceptance remain pending.
- Existing debug Android HTTP changes and historical documentation are preserved. No commit had been made when this handoff snapshot was written.

See [PHASE_5_5_PROGRESS_AUDIT.md](PHASE_5_5_PROGRESS_AUDIT.md) and [PHASE_5_5_TESTING_REPORT.md](PHASE_5_5_TESTING_REPORT.md) for current results and the Supabase/Android walkthrough. [PHASE_5_IMPLEMENTATION.md](PHASE_5_IMPLEMENTATION.md) records the historical implementation and API contracts.

## Remaining sequence and completion

| Phase | Scope | Status |
|---|---|---|
| 5 | Authentication and user management | Source implemented; external/runtime acceptance pending |
| 5.5 | Testing and stabilization of Phases 1–5 | Conditionally complete for development progression; physical acceptance pending |
| 6 | Community fuel station mapping, fuel catalog and duplicate detection | Implemented and automatically/real integration verified; physical acceptance pending (95%) |
| 7 | Nearby station discovery, search and filters | Not started |
| 8 | Enhanced station details and contribution history | Not started |
| 9 | OpenStreetMap fuel station data import restricted to Nerul | Not started |
| 10 | Report reliability, persistent photo retry and basic moderation | Not started |
| 11 | Final UI refinement, integration testing and Android APK build | Not started |

The account/reporting demonstration exists in source. Student-project completion remains partial until these functional milestones and Android acceptance pass; commercial infrastructure and optional cloud hosting do not define completion.

---

# Historical handoff — preserved verbatim, superseded above

# Octane — Comprehensive Project Handoff

Last reviewed: 2026-12-09 (Asia/Calcutta)

This document is a handoff snapshot of the repository and the context visible in the current chat. It cannot recover decisions that exist only in conversations on another ChatGPT/Codex account. Add those explicitly in the chat-only section below.

## 1. Project overview

- **Name:** Octane
- **Goal:** A cross-platform mobile app and geospatial service for community fuel-station mapping and reporting fuel availability, with location-based verification and optional photo evidence.
- **Problem:** People need recent, nearby information about which fuels or charging products a station offers and whether each is available. Conventional fuel, CNG, EV charging, and branded high-octane petrol are represented in one normalized catalog.
- **Initial geography:** Nerul, Navi Mumbai, Maharashtra, India. The app defaults to latitude 19.0330, longitude 73.0160, zoom 14.
- **Intended users:** Drivers and riders looking for nearby fuel/charging; community contributors reporting availability and evidence; future moderators/admins maintaining station quality. These audiences are implied by the product and schema; role-specific workflows are not implemented.
- **Status:** Repository foundation and core nearby/report/photo prototype are present. The root README marks Phase 1 foundation complete and documents Phase 4 report-photo evidence. Several major product areas remain placeholders. This is a development prototype, not a production-ready service.
- **Scope caution:** This summary reflects code and docs inspected in this checkout. Previous-account chat history was not available to inspect.

## 2. Tech stack and versions

### Mobile

- Flutter, declared constraint >=3.29.0; Dart >=3.7.0; package version 0.1.0+1.
- State: flutter_riverpod ^2.5.1 and riverpod_annotation ^2.3.5. Current code uses providers and StateNotifier; generated Riverpod code is not evident.
- Routing: go_router ^13.2.0 with a ShellRoute and four-tab bottom navigation.
- HTTP: dio ^5.4.1 and http_parser ^4.0.2.
- Map/location: maplibre_gl ^0.27.1, geolocator ^11.0.0. Default style URL is OpenFreeMap Liberty: https://tiles.openfreemap.org/styles/liberty. A local style asset also exists at mobile/assets/map_style/osm_liberty.json.
- Photo input: image_picker ^1.0.7 and camera ^0.10.5+9. The current picker abstraction uses image_picker.
- Planned local persistence dependencies: drift ^2.16.0, drift_flutter ^0.2.7, sqlite3_flutter_libs ^0.5.21, path_provider ^2.1.2, flutter_secure_storage ^9.0.0. Actual LocalStorage implementation is currently in-memory; Drift tables/database are not present.
- Other UI/model packages: intl ^0.19.0, uuid ^4.3.3, cached_network_image ^3.3.1, flutter_svg ^2.0.10+1.
- Tests/lints/code generation dependencies: flutter_test, flutter_lints ^3.0.0, build_runner ^2.4.8, drift_dev ^2.16.0, riverpod_generator ^2.4.0.
- Android project exists. Gradle takes compile/target SDK versions from Flutter; README describes the target as API 36. Android Gradle/Kotlin target Java 17. No mobile/ios directory was present in the checkout inventory; iOS setup/build is not evidenced.
- Android application ID is still the generated example value com.example.octane. Release currently signs with the debug signing config.

### Backend and data

- Python >=3.11.
- FastAPI >=0.110,<1; Uvicorn >=0.28,<1; Pydantic >=2.6,<3; pydantic-settings >=2.2,<3.
- SQLAlchemy async 2.x >=2.0.28,<3; asyncpg >=0.29,<1; GeoAlchemy2 >=0.14.4,<1; Shapely >=2,<3; Alembic >=1.13.1,<2.
- Pillow >=10.2,<13 for image decoding and normalization; python-multipart for uploads; httpx for API/test clients.
- pytest >=8.1,<9, pytest-asyncio >=0.23.5,<1, pytest-mock >=3.12,<4. Backend pytest config uses asyncio_mode=auto and tests/.
- Database container: postgis/postgis:16-3.4 (PostgreSQL 16, PostGIS 3.4). Spatial columns use PostGIS GEOGRAPHY(POINT, 4326).
- Supabase Auth/Storage appears in the intended architecture and settings, but credentials in backend/app/core/config.py are placeholders. The running prototype creates a local mock auth schema and uses local filesystem storage; Supabase authentication/storage is not wired.
- No CI, production deployment, Kubernetes, or cloud infrastructure configuration was present in the repository inventory.

## 3. Architecture and important modules

### End-to-end flow

1. Flutter MapScreen asks LocationService for a high-accuracy location.
2. MapController calls StationRepository.getNearby, which uses ApiClient/Dio to call GET /api/v1/stations/nearby.
3. FastAPI builds a PostGIS geography point, finds stations with ST_DWithin, calculates meter distances, then joins offered fuel products and the station_current_availability view.
4. A station marker opens a details bottom sheet. It shows fuel status/freshness, loads evidence from GET /api/v1/stations/{station_id}/images, and opens the report sheet.
5. The report sheet submits GPS coordinates, accuracy, selected fuel, and availability to POST /api/v1/reports/availability. The API verifies location and returns the new report/current state.
6. If a photo was selected, the app uploads it separately to POST /api/v1/reports/{report_id}/images. The server decodes/re-encodes it, writes it via the ImageStorage adapter, stores metadata, and returns an API URL. The app can retry the image without resubmitting the report.
7. Evidence metadata is listed by report/station and image bytes are served by GET /api/v1/images/{image_id}.

### Main folders/files

- README.md — project architecture, phase status, setup, geographic rules, and photo-evidence operational notes.
- PROJECT_CONTEXT.md — this handoff.
- docker-compose.yml — PostgreSQL/PostGIS and backend development services with named database/upload volumes.
- backend/app/main.py — FastAPI app, CORS, root health, OpenAPI/Swagger/Redoc paths.
- backend/app/api/v1/router.py and backend/app/api/v1/endpoints/ — health, nearby stations, report submission, and image evidence routes.
- backend/app/core/constants.py — status/category enums and threshold defaults.
- backend/app/core/config.py — settings, configurable thresholds, freshness windows, upload limits, and effective-distance calculation.
- backend/app/models/ — SQLAlchemy models plus station availability view model.
- backend/app/schemas/ — request/response Pydantic models.
- backend/app/services/image_processing.py — image validation/normalization.
- backend/app/services/image_storage.py — ImageStorage protocol and filesystem adapter.
- backend/init-scripts/01-init-postgis.sql — extensions, schema, indexes, and current-availability view.
- backend/init-scripts/02-seed-data.sql — nine fuel products, four sample stations, and their offerings.
- backend/migrations/versions/20260927_01_image_report_unique.py — additive partial unique index migration.
- backend/tests/ — API, PostGIS, verification, storage, and image tests.
- mobile/lib/main.dart, app.dart — Flutter bootstrap, ProviderScope, theme, router.
- mobile/lib/routing/app_router.dart — four bottom tabs/routes.
- mobile/lib/core/config/ — API and map URLs, Nerul anchor, mobile threshold constants.
- mobile/lib/core/network/ — ApiClient and ApiEndpoints.
- mobile/lib/core/location/location_service.dart — device location and permission handling.
- mobile/lib/core/storage/local_storage.dart — abstract cache/report queue and in-memory implementation.
- mobile/lib/features/map/ — map controller/screen, station details, evidence gallery.
- mobile/lib/features/stations/ — station models/repository, availability report sheet, image picker/validator, image metadata models, in-memory pending-upload state.
- mobile/test/ — widget and report/evidence tests.

### Design decisions encoded in the code/docs

- Keep coordinates as geodetic geography points in SRID 4326 and use PostGIS distance/within functions so distances are in meters.
- Fuel products (including branded products such as XP95/XP100/Power95/Speed97) are rows in fuel_types, not hard-coded product control flow. Categories include conventional, gas, electric, premium petrol; SQL/Python also allow an alternative category.
- Availability history is append-only reports plus per-fuel report items; current status is derived from the newest report per station/fuel.
- A report is persisted before optional photo upload. Photo failure is an image-only retry; it must not create a duplicate availability report.
- One evidence image per report is enforced by a partial unique database index. Retry after a lost response is idempotent when the server already has the image.
- Do not trust client filename, MIME header, EXIF GPS, or EXIF timestamp. Validate decoded bytes and use server-validated report coordinates/time.
- Local disk evidence storage is replaceable behind the ImageStorage protocol, but it is development-only. Authentication, authorization, moderation/retention, and production object storage remain follow-ups.
- Current reports use one stable development reporter identity until authentication is implemented.

## 4. Implementation status by feature

Status below is based on repository inspection, not a fresh runtime test.

| Feature | Status | Evidence / limits |
|---|---|---|
| Repo foundation, Docker DB/backend, PostGIS DDL, SQLAlchemy models, health probes | Completed as documented | Root README Phase 1 checklist. |
| Seeded Nerul fuel catalog/stations | Completed for prototype | SQL seeds 9 fuel types and 4 stations; these are baseline sample data, not verified live listings. |
| Nearby station API | Implemented | GET /stations/nearby in stations.py, with spatial search, sorting, optional fuel/status filters. |
| Map and station markers | Partially complete | MapScreen and MapController fetch GPS/nearby stations, render MapLibre circles, refresh, show location/API errors, and open station details. |
| Station details and availability display | Partially complete | Details use nearby response data; there is no independent station detail/history API. Shows status and freshness. |
| Availability report | Implemented for one fuel item per submission | Report sheet and POST /reports/availability; report model supports item relationships, but current request/UI submits one fuel type at a time. |
| Photo evidence capture/upload/list/view/retry | Implemented for development | Camera/gallery picker, client size/signature check, server decoding, storage, station gallery, detail dialog, retry. Pending image state is in memory, not durable across app process loss. |
| Current availability view/freshness | Implemented | SQL view selects newest report per station/fuel and assigns freshness. |
| Nearby, Add, Profile tabs | Not implemented beyond placeholders | Routes in app_router.dart render PlaceholderScreen. |
| Station creation/editing and duplicate-station warning workflow | Not implemented | ApiEndpoints has constants for these flows, but backend has no station create/check-duplicate route. README describes the intended duplicate-station threshold. |
| Fuel-type catalog/list endpoint | Not implemented | ApiEndpoints advertises /fuel-types, but there is no endpoint/model response route; fuel information is embedded in nearby results and database seeds. |
| Station detail, availability history, report detail APIs | Not implemented | Some path helpers exist in ApiEndpoints but no backend routes are registered. |
| Authentication/profile/roles/reputation workflow | Not implemented | Settings/model placeholders exist; API uses a fixed development reporter. No auth middleware or profile routes. |
| Durable offline cache and report queue | Not implemented | LocalStorage is an in-memory mock; no Drift schema/database or sync worker exists. |
| iOS target | Not evidenced / needs setup check | No mobile/ios tree appeared in this checkout. |
| Production deployment/storage/security | Not started | Compose is development setup; image storage is local, GET images is unauthenticated/public-cache, and there is no production auth/moderation/retention design. |
| Runtime/test health | Not checked for this handoff | Test files exist, but no tests or device build were run while writing this document. No claim that the current branch passes. |

### Current mobile screens/state

- App starts at /map; MaterialApp.router uses GoRouter. ThemeMode defaults to dark.
- Bottom tabs: Map (working), Nearby (placeholder), Add (placeholder), Profile (placeholder).
- MapController is a Riverpod StateNotifierProvider of AsyncValue<MapScreenData>. It obtains GPS, calls nearby API, and emits loading/error/data. The map defaults to the Nerul anchor until location is ready.
- MapLibre shows the user location, station circles, attribution control, and a refresh button. Circle taps open a station bottom sheet.
- Station detail bottom sheet shows station name/brand/distance, offered fuels with availability/freshness, evidence gallery, and Report availability action.
- Report sheet selects a fuel from that station, one of AVAILABLE/UNAVAILABLE/LIMITED/UNKNOWN, requests GPS, optionally picks camera/gallery photo, submits report then uploads photo.
- PendingEvidenceUpload is an in-memory provider so station details can offer Retry photo upload after closing a failed sheet. It is not backed by Drift, and cannot guarantee retention across app termination.
- ApiClient uses Dio with 10-second connect and receive timeouts and JSON defaults; uploads override content type for multipart.
- LocationService checks service enabled and permission; requests permission if denied; returns high-accuracy lat/lon/accuracy/timestamp or a user-facing error.
- LocalStorage interface has init/cacheStation/getCachedStation/queuePendingReport/getPendingReports/clearSyncedReport methods; InMemoryLocalStorage is not wired into the API/report workflow.
- No account/session screen, fuel filter UI, station add flow, or functional Nearby/Profile screens is present.

## 5. Business logic, thresholds, validation, and product rules

### Geographic verification

Backend defaults in backend/app/core/constants.py and Settings:

- VERIFIED_DISTANCE_M = 50.0 m
- POSSIBLE_DISTANCE_M = 150.0 m
- DUPLICATE_WARNING_DISTANCE_M = 50.0 m
- MAX_ACCEPTABLE_GPS_ACCURACY_M = 35.0 m
- DEFAULT_SEARCH_RADIUS_M = 5,000 m
- MAX_SEARCH_RADIUS_M = 50,000 m
- Nerul anchor = latitude 19.0330, longitude 73.0160; default zoom = 14.0

Calculation in Settings.calculate_effective_distance:

Effective distance = max(0, raw ST_Distance(station geography, report geography) - max(0, GPS accuracy metres))

Status in Settings.evaluate_verification_status:

- VERIFIED when effective distance <= VERIFIED_DISTANCE_M (default 50 m)
- POSSIBLE when effective distance > 50 m and <= POSSIBLE_DISTANCE_M (default 150 m)
- MISMATCH when effective distance > 150 m
- POST /reports/availability rejects MISMATCH with HTTP 422; accepted reports persist the raw distance in verification_distance_meters, not the effective distance.
- Request latitude must be -90..90; longitude -180..180; GPS accuracy must be >=0 in Pydantic and <=35 m in endpoint validation. A fix with accuracy >35 m is rejected.
- Thresholds are environment-configurable; the formula is not hard-coded to the defaults.

The README also describes a pre-creation duplicate-station proximity warning at 50 m. There is no station-creation/check-duplicate API yet. In current code, DUPLICATE_WARNING_DISTANCE_M is used by the repeated-report guard too.

### Repeated report guard

- Current unauthenticated prototype uses fixed reporter UUID 00000000-0000-0000-0000-000000000099 and development-reporter@octane.invalid.
- Reject with HTTP 409 if the same reporter has a report for the same station, same fuel type, same availability status, in the preceding 5 minutes, whose report location is within 50 m (ST_DWithin) of the new report.
- Different fuel/status, different station, older report, or location outside 50 m does not match this guard.
- This is an accidental-repeat guard for the shared development identity, not production per-user abuse protection.

### Nearby search

- Required coordinates are range-validated. radius_m defaults to 5,000, must be >0, and must be <=50,000.
- ST_DWithin uses Geography and meter radius, then ST_Distance results are ordered nearest first.
- Only station-fuel associations marked is_available_product=true are included.
- If a fuel_type_id filter is provided, retain stations that offer that fuel. If availability_status is supplied, retain stations with at least one included fuel whose current status matches.
- A fuel with no report is UNKNOWN with null freshness/reported_at.
- Current availability takes the newest report per station/fuel, even if its verification_status is POSSIBLE; the view does not filter by verification result.

### Availability/freshness

- Availability enum: AVAILABLE, UNAVAILABLE, LIMITED, UNKNOWN.
- Freshness cutoffs are based on report time:
  - FRESH at age <=30 minutes
  - RECENT at age <=2 hours (beyond 30 minutes)
  - AGING at age <=6 hours (beyond 2 hours)
  - STALE after 6 hours
- SQL view uses reported_at >= now()-30 minutes, >= now()-2 hours, >= now()-6 hours. Image evidence list recomputes equivalent labels in Python. These are freshness labels, not confidence scores.

### Photo evidence

- Optional one image per availability report.
- Client picker requests image quality 88 and max width/height 2,200 px. Client rejects files >8 MiB and checks JPEG/PNG/WebP signatures from file bytes.
- Server default limits: 8,388,608 bytes (8 MiB), 40,000,000 decoded pixels; allowed MIME types default to image/jpeg, image/png, image/webp. Limits/MIME allow-list are configurable.
- Server reads upload in 64 KiB chunks and rejects an empty file (422) or raw/processed file above the limit (413).
- Server uses Pillow to decode and verify actual format; supplied filename/content-type are not trusted. Reject unsupported formats, disallowed formats, animated files (n_frames != 1), decompression-bomb conditions, invalid content, and images above pixel cap.
- EXIF orientation is applied, then image is re-encoded without copied EXIF: JPEG quality 90/optimize, PNG optimize, WebP quality 90/method 4. JPEG is converted to RGB if needed; WebP uses RGB/RGBA/L as appropriate.
- The evidence location is copied from the report's backend-validated point, with the report GPS accuracy. captured_at is set to report.reported_at. Original EXIF GPS/time are not trusted or retained.
- Storage keys are generated UUID hex plus .jpg/.png/.webp, never client filenames; file storage validates key format/path traversal and uses restrictive directory/temp-file permissions where supported.
- Initial upload returns 201. If report already has an image, retry returns the existing image as 200; database uniqueness handles concurrent attempts. A failed metadata commit removes the just-written file.
- Image retrieval returns the stored MIME type and Cache-Control: public, max-age=86400. There is no authorization check on GET.
- Local storage path defaults under OS temp for direct host runs. Compose mounts named volume octane_uploads at IMAGE_STORAGE_DIR (default /data/octane/uploads); database volume is octane_pgdata. README warns to remove only octane_uploads when intentionally discarding evidence, not octane_pgdata.

## 6. Database, models, indexes, view, and seeds

### Schema

PostgreSQL uses uuid-ossp and postgis extensions. All spatial data is GEOGRAPHY(POINT, 4326); use longitude, latitude ordering when constructing points.

- auth.users — local mock of Supabase auth user IDs in standalone PostGIS setup. Has UUID id, email, created_at.
- users — profile keyed by auth.users.id; email, name, role, reputation_score, total_reports, verified_reports, created_at, updated_at. Role CHECK: USER, MODERATOR, ADMIN.
- fuel_types — UUID id, unique code, name, category, description, is_active, display_order, JSONB metadata, created_at. Category SQL CHECK allows CONVENTIONAL, GAS, ELECTRIC, PREMIUM_PETROL, ALTERNATIVE.
- fuel_stations — UUID id, name, operator, address, city/state/country/postal_code, location geography, is_verified, verification_status, created_by, timestamps. Station status CHECK: OFFICIAL, VERIFIED, COMMUNITY_ADDED, SUSPICIOUS.
- station_fuel_types — many-to-many association, composite primary key (station_id, fuel_type_id), is_available_product, created_at.
- availability_reports — UUID id, station_id, user_id, reported_at, report_location geography, gps_accuracy_meters, notes, verification_status, verification_distance_meters, created_at.
- availability_report_items — UUID id, report_id, fuel_type_id, status, created_at; unique (report_id, fuel_type_id). Status CHECK: AVAILABLE, UNAVAILABLE, LIMITED, UNKNOWN.
- images — UUID id, user_id, nullable station_id/report_id, storage_bucket/path, file_name, mime_type, file_size_bytes, capture_location geography, gps_accuracy_meters, captured_at, uploaded_at. FK station/report deletion sets the corresponding image reference null; user deletion cascades.

### Relationships and indexes

- FuelStation to FuelType is many-to-many through StationFuelType.
- FuelStation has many AvailabilityReports; each report has one or more AvailabilityReportItems in schema and may have an Image. Current API creates one item per request.
- Users relate to created stations, reports, and images.
- Spatial GiST indexes: fuel_stations.location, availability_reports.report_location, images.capture_location.
- Other explicit/ORM indexes include station operator/city/name; fuel_types.code/category; reports station/time/user; report item report/fuel; images station/report/user; relevant foreign keys.
- uq_report_fuel_type is unique (report_id, fuel_type_id).
- uq_images_report_id_not_null is a partial unique index on images(report_id) WHERE report_id IS NOT NULL. It is in fresh-init SQL and migration 20260927_01.
- station_current_availability is a regular SQL view, not a materialized view. It ranks reports by reported_at DESC for each station_id/fuel_type_id, selects row_number=1, and returns status, report time/status/id, and freshness.

### Seed catalog and sample locations

Fuel catalog:

- PETROL: Petrol (Regular), CONVENTIONAL
- DIESEL: Diesel (Regular), CONVENTIONAL
- CNG: Compressed Natural Gas, GAS
- EV_FAST_DC: EV Fast Charging (DC), ELECTRIC; metadata connector_types CCS2 and GB/T, max_kw 60
- EV_SLOW_AC: EV Destination Charging (AC), ELECTRIC; Type 2, max_kw 22
- XP95: IndianOil XP95, PREMIUM_PETROL, octane_rating 95
- XP100: IndianOil XP100, PREMIUM_PETROL, octane_rating 100
- POWER95: HPCL Power 95, PREMIUM_PETROL, octane_rating 95
- SPEED97: BPCL Speed 97, PREMIUM_PETROL, octane_rating 97

Seed stations (longitude, latitude; all Navi Mumbai/Maharashtra/India, postal code 400706, seed status VERIFIED):

- Indian Oil Auto Care Centre: 73.01625, 19.03305; offers Petrol, Diesel, CNG, XP95.
- Bharat Petroleum LP Fuel Point: 73.01802, 19.02851; offers Petrol, Diesel, Speed97.
- HPCL Palm Beach Fuel Station: 73.02105, 19.04102; offers Petrol, Diesel, EV Fast DC, Power95.
- Mahanagar Gas CNG Dispensing Station: 73.01201, 19.03603; offers CNG.

These are bootstrap records in SQL, not confirmed live operational availability.

## 7. API contracts

Base path is /api/v1 except root health. Swagger: /api/v1/docs; OpenAPI JSON: /api/v1/openapi.json; ReDoc: /api/v1/redoc. No API authentication is currently configured.

### Health

- GET /health — root liveness response: status, service octane-backend, version 0.1.0, environment, timestamp, null database/postgis fields, configured thresholds and Nerul anchor.
- GET /api/v1/health?check_db=false — same plus optional DB/PostGIS check. With check_db=true it runs SELECT PostGIS_Version(); database_connected and postgis_available become booleans. The endpoint still returns status healthy even if the DB check fails; callers must inspect those fields.

### Nearby stations

- GET /api/v1/stations/nearby
- Query: required latitude [-90,90], longitude [-180,180]; optional radius_m >0 and <=50,000 (default 5,000); optional fuel_type_id UUID; optional availability_status enum.
- Response: user_location {latitude, longitude}, radius_m, stations[]. Each station has id, name, brand (operator), latitude, longitude, distance_m, verification_status, and fuel_types[]. Each fuel has id, name, category, availability_status, nullable freshness and reported_at.
- Order nearest first. Unknown availability is returned if no report. Filters are applied to offered products/current status.

### Submit availability

- POST /api/v1/reports/availability
- JSON body: station_id UUID, fuel_type_id UUID, availability_status (AVAILABLE/UNAVAILABLE/LIMITED/UNKNOWN), latitude, longitude, gps_accuracy_meters (default 0).
- Success: HTTP 201; id, station_id, fuel_type_id, fuel_type_name, availability_status, verification_result, distance_from_station_meters (raw distance), created_at, current_availability {availability_status, freshness, reported_at}.
- 404 if station missing or fuel type missing/inactive; 422 if fuel is not offered, GPS accuracy >35 m, coordinates invalid, or location verification is MISMATCH; 409 matching duplicate in 5-minute/50-metre guard.
- A stable development reporter is created in auth.users/users as needed. This is not a signed-in identity.

### Evidence images

- POST /api/v1/reports/{report_id}/images
- Multipart form field: image_file.
- First successful attach: HTTP 201; response id, report_id, station_id, mime_type, file_size_bytes, uploaded_at, image_url. Idempotent already-attached retry returns HTTP 200 with existing receipt; concurrent collision can resolve to existing image or 409.
- 404 unknown report; 403 if report user is not the fixed development reporter; 413 empty/oversized limits as appropriate (empty is 422); 422 unsupported/invalid image; 500 storage/database failure.
- GET /api/v1/reports/{report_id}/images — list evidence for a report, newest report time first.
- GET /api/v1/stations/{station_id}/images — list evidence for a station, newest report time first.
- List item extends upload receipt with reported_at, fuel_type_name, availability_status, verification_status, freshness.
- GET /api/v1/images/{image_id} — image bytes with MIME type and public 24-hour cache; 404 if metadata/file is missing.
- There is no station/fuel catalog CRUD, station details/history, report details, auth/profile, or station-create API yet. ApiEndpoints.dart has constants for several planned paths; they do not imply server routes exist.

## 8. Mobile app details

- Entry: main.dart wraps OctaneApp in ProviderScope.
- App: MaterialApp.router; dark theme is the default.
- Navigation: GoRouter initial path /map. ShellRoute bottom bar routes /map, /nearby, /add, /profile. Only /map is functional; other destinations use PlaceholderScreen.
- Map state: mapControllerProvider holds AsyncValue<MapScreenData>. MapController.load reads the current location and calls the nearby station repository.
- Map: MapLibre map with OpenFreeMap Liberty default style, initial Nerul camera, device location, station circles, attribution button, refresh, retry/error/no-results cards. Circle tap opens details.
- Station model: FuelStation includes identity/name/brand/coordinates/distance/verification/fuels. StationFuel includes category/status/freshness/time. Unknown values map to UNKNOWN.
- Repository: StationRepository implements nearby search, report submission, multipart image upload, station evidence listing. It does not implement fuel catalog or station CRUD.
- Report sheet: defaults to first offered fuel and AVAILABLE; collects current GPS on opening and again at submit; enforces 35 m accuracy on client before API; optional camera/gallery photo; photo controls disabled after report submission; upload-only retry path.
- Picker/validator: EvidenceImagePicker wraps image_picker; quality 88, max dimension 2,200. EvidenceImageValidator checks <=8 MiB and JPEG/PNG/WebP file signatures; server performs real decode/format/pixel validation.
- PendingEvidenceUpload is an in-memory provider so station details can offer Retry photo upload after closing a failed sheet. It is not backed by Drift, and cannot guarantee retention across app termination.
- Station detail shows availability/freshness and photo thumbnails; opening a thumbnail shows full image with status/time and an older-photo warning for AGING/STALE. Evidence load has a retry control.
- ApiClient uses Dio with 10-second connect and receive timeouts and JSON defaults; uploads override content type for multipart.
- LocationService checks service enabled and permission; requests permission if denied; returns high-accuracy lat/lon/accuracy/timestamp or a user-facing error.
- LocalStorage interface has init/cacheStation/getCachedStation/queuePendingReport/getPendingReports/clearSyncedReport methods; InMemoryLocalStorage is not wired to the API/report workflow.
- No account/session screen, fuel filter UI, station add flow, or functional Nearby/Profile screens is present.

## 9. Development, running, tests, deployment, and known gaps

### Local development

- Database only: docker compose up -d db
- Full Compose stack can be built/run with docker compose up -d --build. Compose sets backend async/sync DB URLs and development thresholds/image settings. Database defaults are postgres/postgres and database octane; local defaults only.
- Direct backend: create/activate a Python 3.11+ venv under backend, install backend/requirements.txt, run uvicorn app.main:app --reload --port 8000 from backend.
- API docs are available at http://localhost:8000/api/v1/docs.
- Android emulator default API URL is http://10.0.2.2:8000/api/v1. Override with --dart-define=API_BASE_URL=.../api/v1 for a physical phone; the phone must reach the host. README recommends HTTPS for a physical device unless the debug network policy allows LAN HTTP.
- Current debug Android manifest has an uncommitted usesCleartextTraffic=true override intended for debug builds. The README sentence saying the manifest does not opt into cleartext is stale for the current checkout; the main/release manifest has no such flag. Review the uncommitted debug change before promoting any network policy.
- Database init scripts are applied by the Postgres image on first initialization of its data directory. Existing databases need Alembic migration; README suggests docker compose build backend, docker compose up -d backend, then docker compose exec backend alembic upgrade head for the one-image-per-report index.
- Compose named volumes: octane_pgdata and octane_uploads. Uploads persist across backend container recreation.

### Tests and smoke checks present

- Backend: test_health.py, test_thresholds_unit.py, test_nearby_stations.py, test_availability_reports.py, test_image_storage.py, test_image_endpoints.py.
- Mobile: widget_test.dart and report_availability_sheet_test.dart.
- Run backend tests from backend with pytest; run Flutter tests from mobile with flutter test. Tests were not run while creating this handoff.
- README recommends a physical Android smoke test: camera and gallery selection, report/photo success, station evidence after reopening, denied camera access, invalid/oversized image, network interruption and photo-only retry, and map/markers/location/status checks. Automated tests do not replace this device check.

### Known limitations / next work

1. Decide whether to complete the station contribution flow: station creation, duplicate check near the documented 50 m threshold, offered-fuel selection, server validation, and UI.
2. Add functional Nearby, Add, and Profile screens; add fuel catalog, station detail/history, and report detail APIs if those screens need them.
3. Replace the fixed development reporter with Supabase Auth or another real identity provider; enforce ownership/moderator authorization and update the development-only upload restriction.
4. Persist cached stations, pending reports, and pending image uploads using Drift; implement a deliberate offline sync/conflict policy.
5. Plan moderation, abuse controls, privacy/retention, evidence deletion, and authenticated image access before public deployment. Replace local filesystem adapter with object storage while retaining stable API URLs.
6. Set a real Android application ID, release signing, production HTTPS configuration, and verify/create iOS project/build setup.
7. Reconcile root README's cleartext-network note with current debug-only manifest override.
8. Tests/device behavior and branch status still need to be checked in the new environment; do not assume this snapshot has passed.

## 10. Current checkout state and transfer instructions

- Checkout: D:/octane
- Branch: main tracking origin/main at last status check.
- Existing uncommitted change: M mobile/android/app/src/debug/AndroidManifest.xml. It adds android:usesCleartextTraffic=true for debug builds.
- This handoff file is newly created/updated here and was untracked at last status check. Include it when transferring the workspace. Do not discard the manifest change unless intentionally reviewed.
- ChatGPT/Codex chat history is account-scoped and is not carried by copying this repository. This current task did not have access to old-account conversations. Repo-derived statements above should not be presented as a full transcript of old decisions.

### Decisions from old chats to paste here

Add exact messages or a concise record of each decision that is not already captured in code/docs. For each, include what was decided, why, any constraints, and alternatives already rejected. Leave this section explicitly marked incomplete until the old account has been reviewed.

### Suggested first prompt in the new account

Continue work on Octane from this repository. First read PROJECT_CONTEXT.md and README.md. Preserve the existing uncommitted Android debug-manifest change unless I ask to change it. Treat the listed API routes and implementation status as a snapshot, not an assumption that tests pass. Ask me for any old-chat-only decisions that are missing, then continue with this next task: [state the next task].
