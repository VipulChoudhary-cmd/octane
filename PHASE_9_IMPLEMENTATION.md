# Phase 9 — OpenStreetMap fuel station import and integration

Implemented and verified **2026-12-10 (Asia/Calcutta)**. Android, Nerul pilot, ₹0 services, existing local infrastructure. The user's Phase 9 request authorizes this work despite outstanding physical acceptance. No Phase 10 work or commit was performed.

## 1. Executive summary

Phase 9 delivers a reusable administrative importer, offline JSON input, database-enforced read-only dry runs, explicit apply, selected OSM provenance, conservative duplicate review, transactional persistence and JSON/Markdown reports. It integrates incomplete imported stations into existing discovery and Flutter views without establishing fuel stock or station verification.

**Real retrieval succeeded: 4 raw elements, 4 valid candidates, 4 inserted stations, 1 new CNG association, 0 duplicate candidates/conflicts.** Development now has **8 stations**, including the original four seeds. Three imported stations have no established fuel offerings. Repeated apply produced **0 inserts, 0 updates, 0 new offerings**, with four unchanged identities. All original business rows and the availability view remain intact.

Final verification: **298 backend tests**, including **144 real PostgreSQL/PostGIS cases**; **98 Flutter tests**; clean Flutter analysis; dependency resolution and Android debug build passed; **38 existing live smoke checks and 28 Phase 9 live checks** passed. PostGIS is a subset of the backend total. Source implementation is **100%**; Phase 9 including outstanding field acceptance is **95%**; overall project estimate **66%** (§34).

## 2. Implemented functionality

One bounded Overpass POST retrieves fuel nodes, ways and relations. Individual elements are normalized and independently scope checked. A plan compares exact external identities, existing PostGIS duplicate candidates and all input pairs before any insert. Ambiguous records are skipped for review. Apply preserves station UUIDs, creator ownership, trust, reports, evidence and existing product decisions. Source changes and additive supported fuels are repeatable; no absent station/fuel is deleted.

No API import endpoint, mobile import, schedule, worker, paid service, ordinary editing, automatic linking/merging/verification or synthetic report/evidence was added.

## 3. Architecture and design decisions

`app/services/osm_import.py` separates query/retrieval, envelope validation, element normalization, fuel mapping, planning, persistence and report rendering into functions. It reuses `check_scope`, `normalized`, `point`, `duplicate_candidates`, PostGIS geography and the active database catalog. `scripts/import_osm_stations.py` owns the engine/session and transaction, target preflight and filesystem reports. Library planning performs SELECTs; persistence never commits itself. Tests reuse the real API/database fixtures.

For this small dataset, all input-pair comparisons use PostGIS `ST_Distance` in metres. No matching framework, background infrastructure or new dependency is needed. The O(n²) bounded planning strategy is deliberately limited to the small pilot.

## 4. Files created and modified

Created for Phase 9:

- `backend/app/models/osm_station_source.py`
- `backend/app/services/osm_import.py`
- `backend/migrations/versions/20261210_03_osm_sources.py`
- `backend/scripts/__init__.py`, `import_osm_stations.py`, `verify_osm_import.py`
- `backend/tests/test_osm_import.py`, `tests/fixtures/osm/synthetic_nerul.json`, `tests/phase9_live_smoke.py`
- `backend/data/osm/.gitignore`, `README.md`
- `mobile/lib/features/stations/osm_attribution.dart`, `mobile/test/osm_import_test.dart`
- This report, `OSM_NERUL_IMPORT_REPORT.md`, `NERUL_PHYSICAL_ACCEPTANCE_CHECKLIST.md`.

Modified: backend configuration and model exports; Flutter station decoding, Nearby, details, map preview, report-sheet GPS initialization and routed shell; `.env.example`, root README, project context and roadmap. Existing Phase 6–8 modified/untracked work was preserved. The complete Git diff includes those earlier changes. No commit, reset or volume removal occurred.

## 5. Data source

OpenStreetMap via `https://overpass-api.de/api/interpreter`, manually invoked only. Required tag is `amenity=fuel`. Selected provenance retains name, brand, operator, structured address tags, fuel tags and opening hours when present; no editor identity, changeset, unrelated building data or raw topology is stored in the application database. The ignored raw snapshot retains the original public Overpass response for reproducibility.

## 6. Query and retrieval strategy

The query is built from validated existing scope settings:

```text
[out:json][timeout:25][maxsize:16777216];
(
  node["amenity"="fuel"](19.015,72.995,19.055,73.035);
  way["amenity"="fuel"](19.015,72.995,19.055,73.035);
  relation["amenity"="fuel"](19.015,72.995,19.055,73.035);
);
out meta center;
out count;
```

User-Agent: `Octane-Nerul-Student-Pilot/0.1 (local administrative OSM import)`. HTTPS endpoint is configurable, without URL credentials/query strings. Connect timeout 10 s; request timeout 45 s; server query timeout 25 s, maxsize 16 MiB. Response acceptance has a 20 MiB content limit. One POST, no automatic retry, redirect following or instance rotation. HTTP errors, 429, timeout/network failure, invalid JSON, error remarks and invalid envelopes fail clearly. The generated query's final count must be present, last and consistent; truncated JSON/count mismatch fails. Empty complete results are valid and never cause deletion.

Offline hand-prepared fixtures may omit the count when they have no retrieval marker. Snapshots bearing `octane_retrieval` require it. A syntactically valid external file cannot prove geographic exhaustiveness; per-record rejection is reported separately from failed retrieval.

## 7. Geographic scope

Inclusive latitude **19.015–19.055**, longitude **72.995–73.035**, confirmed in repository and runtime configuration. Every node/representative center is finite, numeric, in latitude/longitude range and checked through backend scope policy. No nearby radius is substituted. No scope expansion or administrative dataset was introduced.

This rectangle is an **approximate development boundary**, not Nerul's administrative boundary. Ways intersecting the query bbox can have centers outside it; those centers are rejected. Representative centers can differ from entrances/dispensing areas and are never considered physically verified.

## 8. Normalization

Whitespace is collapsed; meaningful capitalization remains. Name priority: OSM name → brand → operator → `Unnamed fuel station (OpenStreetMap)`. No official name is fabricated. Actual brand and operator remain separate in provenance; the existing station `operator` column receives operator, otherwise brand. The existing public `brand` response is still the alias of that column.

Address joins only available house number, street, place, suburb, city and postcode, suppressing exact duplicate parts. Missing operator/address/city/state/country use empty strings to respect current non-null columns without inventing data; postcode can be null. Scope alone does not fabricate an address. Names/operator/city/postcode respect existing column limits; original selected values remain in JSON provenance. Offered fuels may legitimately be empty. Community creation still requires a nonempty active fuel list and all original validation.

## 9. External identity representation

New `osm_station_sources` table has composite primary key **(element_type, element_id)**, constrained to node/way/relation and positive signed BIGINT ID. It references the unchanged internal station UUID with `ON DELETE RESTRICT`. Multiple reviewed OSM representations can reference one station, but this importer does not establish such links automatically.

Columns: station UUID, optional positive version, optional aware modification time, import/change timestamp and selected tags (JSONB). An index supports station lookup. OSM `user`/`uid` are not retained in this table. Public station schemas expose only the existing source value `OSM`, with no internal import metadata.

## 10. Fuel mapping

Only active catalog codes are used; no hardcoded UUIDs/mobile catalog or new fuel row is introduced.

| OSM tag with yes / true / 1 | Existing catalog code | Decision |
|---|---|---|
| `fuel:diesel` | `DIESEL` | Explicit regular diesel |
| `fuel:cng` | `CNG` | Explicit CNG |
| `fuel:octane_91` | `PETROL` | Existing catalog describes regular petrol as RON 91 |
| `fuel:octane_92`, `_95`, `_98`, `_100` | None | Generic grade cannot identify a specific branded product |
| `fuel:lpg` | None | No current LPG catalog entry |
| Other `fuel:*` | None | Unsupported/ambiguous; report for review |

`XP95`, `XP100`, `POWER95`, `SPEED97`, `EV_FAST_DC` and `EV_SLOW_AC` are never inferred from octane, station brand or `amenity=fuel`. Explicit no/false/0 adds no association and removes none. Ambiguous values and affirmative unsupported tags appear in the candidate report. Missing tags remain unknown. Mapping deduplicates codes and association PKs prevent duplicate station/fuel pairs.

## 11. Missing/ambiguous fuel information

Three real imported stations have empty offerings. They appear in unfiltered Map/Nearby/search/details, do not match a specific fuel filter, and cannot submit a report for an unestablished fuel. Existing offering-correlated availability-filter semantics remain unchanged. Later moderation can review source tags and field evidence to establish accurate offerings; no unrestricted editing workflow was added.

Opening hours and OSM modification times never establish live stock. Existing current-availability view and eligible-report selection are unchanged: new CNG is UNKNOWN with null timestamp/freshness. The 30-minute / 2-hour / 6-hour freshness policy remains authoritative.

## 12. Duplicate strategy

Exact type+ID recognizes a prior import. Other candidates use existing 30 m strong / 100 m review radii and PostGIS queries. Reports include normalized name/operator/brand signals, addresses, distances, source/trust and all input overlaps. Name/operator agreement within the strong band proposes a source association for review; it does not execute it.

All nearby existing records and overlapping input pairs are conservatively flagged. Proximity alone never merges two facilities. Even distinct nearby stations are skipped until reviewed, rather than silently assumed identical or distinct. Input order does not choose a winner: both new node/way representations in a group are skipped. Repeated identities within one input are conflicts. An exact imported identity remains usable when another input representation overlaps it; the new representation remains a conflict. There is no automatic station delete, merge, source reassignment or ambiguous link override.

## 13. Seed handling

All four seed IDs remain intact. Repository SQL and historical reports label them development examples; their actual physical identities remain unresolved. None is within 100 m of a real retrieved candidate. Nearest distances are 1160.55, 642.27, 603.74 and 1653.58 m respectively. Same-brand records at 1620.38 m (Indian Oil) and 2426.56 m (HP) are insufficient identity evidence.

The import report includes nearest candidates and matching signals for every seed. It does not certify any seed as real or synthetic. Historical true/VERIFIED flags are preserved, not renewed field evidence. Safe cleanup: inspect field location/source history and contribution relationships; document a proposed correction/archival of any confirmed development-only record; obtain explicit user approval before changing/removing it. No cleanup or linking was necessary for the safe inserts.

## 14. Verification status

All new rows use existing unverified **COMMUNITY_ADDED**, `is_verified=false`, `source=OSM`, `created_by=NULL`. The enum name is reused as the unverified state; the source distinguishes administrative OSM data from community creation. There is no invented user. Existing independent trust and creator fields are protected. Station trust, report geographic verification and fuel freshness remain separate.

## 15. CLI usage

From the repository root; backend is mounted at `/app`, so `data/osm/...` means `backend/data/osm/...` on the host:

```powershell
# Fetch and dry-run (safe default); optional --snapshot retains response.
docker compose exec -T backend python -m scripts.import_osm_stations --snapshot data/osm/new-snapshot.json
# Fetch only, without a database connection.
docker compose exec -T backend python -m scripts.import_osm_stations --fetch-only --snapshot data/osm/new-snapshot.json
# Deterministic existing snapshot review; no internet request.
docker compose exec -T backend python -m scripts.import_osm_stations --input data/osm/nerul-2026-12-10.json --dry-run --report-prefix data/osm/nerul-dry-run
# After reviewing the report and backing up the named target:
docker compose exec -T backend python -m scripts.import_osm_stations --input data/osm/nerul-2026-12-10.json --apply --expect-database octane --report-prefix data/osm/nerul-applied
```

Exit codes: **0** success without rejected/conflicting records; **2** completed plan/import with records requiring review (safe records may have committed); **1** failure; argparse invalid arguments also use standard code 2 with usage output. No interactive input. Counts print before persistence. Apply requires `ENVIRONMENT=development`, a local host (`db`/loopback) and exact database-name confirmation. Target output omits credentials. Failed runs write a `.failure.json` diagnostic. A post-commit report-write failure explicitly says the import committed; inspect with dry-run before retrying.

## 16. Dry-run behavior

`--dry-run` or no mode flag performs planning in `SET TRANSACTION READ ONLY`. There are no speculative ORM inserts, flushes or rolled-back sequences pretending to be read-only. Counts/report files can be written, but database rows cannot. The real pre-apply dry run proposed **4 inserts / 0 updates / 0 skips / 0 conflicts / 1 association**. Candidate UUIDs are assigned only by apply.

## 17. Transactions

One transaction covers the small apply batch. An importer advisory transaction lock serializes administrative runs; a station-table write lock prevents a community insert being committed between duplicate checking and import insertion. Locks are held only for local planning/persistence, never during network retrieval. Source and fuel constraints cause a full rollback; no station is committed without its provenance. Conflict records are skipped while safe records may commit. This does not implement general report/community concurrency hardening.

## 18. Idempotency and protected fields

Unchanged input performs no row update, including import timestamps. Exact identity preserves internal UUID. Permitted source-managed fields are the provenance row's selected tags/version/modification/import timestamp. Older/incomplete source revisions cannot regress known source version/time. Source tags describe the latest accepted source snapshot, not a verified station correction.

Existing station name/operator/address/geography/city/postcode, source, verification, ownership and timestamps remain protected after insertion, even when OSM changes them. Missing source values cannot erase these fields. Only unverified, creatorless OSM stations receive additive active fuel associations; existing associations (including manually disabled products) are retained. Independently verified or community-linked rows receive no product changes. Automatic coordinate/name corrections and reviewed links are deferred to moderation. Missing records never cause deletion.

## 19. Schema changes

Alembic **`20261210_03`**, after `20261210_02`, adds only the provenance table, constraints and index. No business table, view, relationship or existing row is rewritten. Bootstrap SQL remains the schema initializer; the new table is created by Alembic after bootstrap. Downgrade is forward-only, matching prior provenance migrations: restore a backup instead of discarding identity history.

## 20. Migration verification

Before development upgrade: ignored `.local/backups/phase9-before.sql`, **23,403 bytes**, created with `pg_dump`. Development hashes were captured before schema changes. Upgrade passed on:

- Existing isolated `octane_phase6_test`.
- New `octane_phase9_upgrade_test`, cloned from the historical Phase 6 upgrade test: **1 user / 4 stations / 12 offerings / 1 report / 1 item / 1 image**, all full-row hashes and availability-view definition preserved through revision 02 → 03.
- Backed-up `octane` development: **1 / 4 / 12 / 0 / 0 / 0**, all existing row/view hashes preserved.

No Docker volume was reset, no database recreated, and no migration was applied to Supabase. The historical clone source was retained. Final development revision: **`20261210_03`**.

## 21. Real retrieval

Successful **2026-12-10 20:46:54 IST** (`15:16:54.078282Z`); OSM base timestamp `15:15:21Z`. Four ways, zero nodes/relations, all four centers in scope, zero malformed/out-of-scope records. One public request only. Snapshot: ignored `backend/data/osm/nerul-2026-12-10.json`, SHA-256 `FA18A68A1CBAF73CEC7D9AC32E34E070824000FB9B4980179806033EDEF16FD9`.

This result is neither an exhaustive pilot inventory nor proof of current operation. Node/relation support is fixture verified; this live response happened to contain only ways.

## 22. Dry-run report

Human summary: [OSM_NERUL_IMPORT_REPORT.md](OSM_NERUL_IMPORT_REPORT.md). Detailed local JSON/Markdown: `backend/data/osm/nerul-dry-run.*`, `nerul-applied.*`, `nerul-repeat.*`. Reports record retrieval/source/query/bbox, every normalized candidate/action/trust, missing/unsupported fuels, invalids, duplicate distances/signals and all seed reviews. Generated snapshots/reports are intentionally ignored; synthetic tests, artifact README and checked-in-intended human summary remain reviewable source files. No Git commit has been made.

## 23. Applied results

**4 inserted / 0 updated / 4 existing preserved / 4 OSM-linked / 0 skipped duplicates / 0 unresolved import conflicts / 3 without known offerings / 1 new fuel association**. All four imported rows are unverified with null creator. Repeat apply returned four unchanged and zero inserts/updates/associations. A second repeated apply plus source-row fingerprints confirmed the same result.

## 24. Post-import integrity

| Data | Before | After |
|---|---:|---:|
| Stations | 4 | 8 |
| Existing stations preserved | 4 | 4 |
| OSM identities | 0 | 4 |
| Users | 1 | 1 |
| Catalog fuels | 9 | 9 |
| Station/fuel pairs | 12 | 13 |
| Reports / items / evidence | 0 / 0 / 0 | 0 / 0 / 0 |
| Historical verified seeds | 4 | 4 |
| New unverified OSM stations | 0 | 4 |

Full-row hash membership proves every original business row remains. Exact sorted source hashes after repeat prove timestamps/tags/identities were unchanged. The availability-view definition hash also matches. Real isolated tests additionally preserve a populated community station's owner, history, photo metadata and own contribution counts.

## 25. Flutter integration

OSM decodes through the existing station model/repository and native marker flow. Details/map preview show `OpenStreetMap` source and existing unverified label. Empty brand/address are handled; absent/blank incoming names have a defensive fallback. Map/Nearby/details explain unknown offerings. Details/map preview disable reporting without established fuels; the report sheet avoids a pointless GPS request, and the backend still rejects unoffered products. Known imported fuel displays UNKNOWN. Existing catalog filters remain dynamic.

The routed shell adds visible station-data attribution above navigation, with a dialog containing source/license information and selectable full URLs. Native map/style attribution and the existing OpenFreeMap tile provider remain. Native layout/MapLibre/GPS acceptance is still pending.

## 26. Licensing and attribution

Verified on 2026-12-10 using authoritative sources. OSM data is licensed under ODbL and requires source credit/license notice; app and reports carry **© OpenStreetMap contributors** and ODbL information. [OSM copyright](https://www.openstreetmap.org/copyright), [OSMF attribution guidance](https://osmfoundation.org/wiki/Licence/Attribution_Guidelines).

Public use or distribution of an adapted database may trigger share-alike and an offer of the derivative database or qualifying alteration files under ODbL §4.4/4.6. Review the database/collective-database classification and distribution method before publishing; this local implementation does not claim definitive legal compliance. [ODbL legal text](https://opendatacommons.org/licenses/odbl/1-0/).

The selected Overpass instance is a shared service with load shedding: keep requests small, infrequent and bounded; do not rotate endpoints to evade throttling. This implementation makes one manual request and saves a reusable snapshot. [Overpass operator usage guidance](https://dev.overpass-api.de/overpass-doc/en/preface/commons.html).

Database licensing does not confer unrestricted map-tile service access. Existing provider attribution is retained; no tile provider was changed and no offline tile downloading was introduced. [OSMF tile-service policy](https://operations.osmfoundation.org/policies/tiles/).

## 27. Automated tests

**64 new backend cases** (45 unit/mock, 19 real database) cover one-request retrieval/errors/rate limits/timeouts/invalid JSON/remarks/completion; node/way/relation positions and scope; optional tags/names/addresses; explicit catalog mapping; source namespaces; dry-run no writes; exact and repeated identities; node/way groups; distances; seed conflicts; conservative source updates; inactive/verified associations; actual unique/FK constraint failure and rollback; CLI review/failure codes; discovery/trust/fuel/history/UNKNOWN; populated community ownership/report/photo/statistic preservation. All external retrieval tests use `httpx.MockTransport`.

Five added Flutter cases cover optional field fallbacks, imported source/unverified details, empty offerings/disabled report, known UNKNOWN fuel, the Map/Nearby shared preview, and visible attribution/license information. Existing filtering/auth/report/photo tests remain. Synthetic fixtures have no claim to real physical existence.

## 28. Real PostGIS integration

Final explicitly selected subset: **144 passed, 0 failed, 0 skipped, 154 deselected**, **13.00 s**. Included in the **298** full-suite total. Uses separate `octane_phase6_test`, real geography, constraints, transactions, SQL view, actual ASGI APIs and temporary test photo storage. Synthetic JWT identities do not prove live Supabase refresh or phone behavior. Tests create/clean their own isolated rows; none mutate development fixtures.

## 29. Regression results and commands

| Check | Phase 8 baseline | Final Phase 9 | Failed / skipped / deselected |
|---|---:|---:|---|
| Full backend | 234 | **298**, 14.69 s | 0 / 0 / 0 |
| PostGIS subset (included above) | 125 | **144**, 13.00 s | 0 / 0 / 154 |
| Full Flutter | 93 | **98**, ~11 s | 0 / 0 / 0 |
| Flutter analysis | Clean | **0 issues** | — |
| Flutter dependencies | Passed | **Passed**, no upgrades | — |
| Existing live smoke | 22 at 4 stations | **38 at 8 stations** | 0 failures |
| Phase 9 live smoke | — | **28** | 0 failures |

Live scripts count read-only request/assertion groups, with overlap; they are not 66 distinct endpoints or physical tests. The Phase 8 script scales four groups per station. Phase 9 checks every imported station's search/details/history/evidence, trust/scope and all nine fuel filters.

Exact commands from `D:\octane`:

```powershell
docker compose ps
docker compose config -q
docker compose exec -T db pg_dump -U postgres -d octane | Set-Content -LiteralPath '.local/backups/phase9-before.sql' -Encoding utf8
docker compose exec -T backend python -m scripts.verify_osm_import --save data/osm/before-phase9.json
docker compose exec -T backend env DATABASE_URL=postgresql+asyncpg://postgres:postgres@db:5432/octane_phase6_test alembic upgrade head
docker compose exec -T db createdb -U postgres -T octane_phase6_upgrade_test octane_phase9_upgrade_test
docker compose exec -T backend env DATABASE_URL=postgresql+asyncpg://postgres:postgres@db:5432/octane_phase9_upgrade_test python -m scripts.verify_osm_import --save data/osm/historical-before.json
docker compose exec -T backend env DATABASE_URL=postgresql+asyncpg://postgres:postgres@db:5432/octane_phase9_upgrade_test alembic upgrade head
docker compose exec -T backend env DATABASE_URL=postgresql+asyncpg://postgres:postgres@db:5432/octane_phase9_upgrade_test python -m scripts.verify_osm_import --compare data/osm/historical-before.json
docker compose exec -T backend alembic upgrade head
docker compose exec -T backend python -m scripts.verify_osm_import --compare data/osm/before-phase9.json
docker compose exec -T backend env TEST_DATABASE_URL=postgresql+asyncpg://postgres:postgres@db:5432/octane_phase6_test pytest -q -p no:cacheprovider --tb=short
docker compose exec -T backend env TEST_DATABASE_URL=postgresql+asyncpg://postgres:postgres@db:5432/octane_phase6_test pytest -q -p no:cacheprovider --tb=short -m postgis
docker compose exec -T backend python -m compileall -q app scripts tests migrations
docker compose exec -T backend python -m tests.phase8_live_smoke
docker compose exec -T backend python -m tests.phase9_live_smoke
docker compose exec -T backend python -m scripts.verify_osm_import --compare data/osm/before-phase9.json --save data/osm/after-import.json
docker compose exec -T backend python -m scripts.verify_osm_import --save data/osm/after-repeat.json
docker compose exec -T backend python -m scripts.import_osm_stations --input data/osm/nerul-2026-12-10.json --apply --expect-database octane --report-prefix data/osm/nerul-repeat
docker compose exec -T backend python -m scripts.verify_osm_import --compare data/osm/after-repeat.json
git -c safe.directory=D:/octane diff --check
```

Retrieval/dry-run/apply commands are in §15/21; the actual retrieval used `--fetch-only --snapshot data/osm/nerul-2026-12-10.json --report-prefix data/osm/retrieval`. Targeted development command used the same pytest arguments plus `tests/test_osm_import.py` (62 passed before two final review-code cases). An intermediate full run passed 296 / PostGIS 142; final totals above supersede those.

From `mobile`: `flutter pub get`; `flutter analyze --no-pub`; `flutter test --no-pub --reporter expanded`; `flutter build apk --debug --no-pub --dart-define-from-file=../.local/mobile-defines.json`. Targeted `flutter test --no-pub --reporter expanded test/osm_import_test.dart` passed five cases. `dart format` ran on all touched/new Dart files. Commands used the approved Docker/SDK access after the initial Docker named-pipe permission denial; Git ownership mismatch uses a per-command safe-directory setting, without global configuration changes.

Initial targeted Flutter analysis found a missing test import and one brace lint; both were corrected, then final analysis/tests passed. One existing Starlette/httpx deprecation warning and Gradle native-access warnings remain nonfatal. Package resolution reports 101 incompatible newer versions without upgrading. No old test was removed/weakened, and no environmental blocker remains.

## 30. Android build

**Passed**, `assembleDebug` **28.3 s**. `mobile/build/app/outputs/flutter-apk/app-debug.apk`, **227,633,781 bytes**. Uses existing ignored public mobile defines. No APK installation, native acceptance, release signing or store delivery is claimed.

## 31. Limitations and scope decisions

The rectangle is approximate; centers can be inaccurate; OSM coverage/tags may be old/incomplete. All four seed identities remain unresolved. Conservative 100 m conflicts can hold distinct stations for review. No existing station metadata correction/source association override is automated. Empty offerings intentionally prevent stock reporting until a later reviewed establishment workflow. Source revision chronology is guarded; current stock is never inferred.

No new packages or credentials were needed. Two optional backend settings (`OSM_OVERPASS_ENDPOINT`, `OSM_USER_AGENT`) were added to the template; current `.env`/mobile defines were unchanged. Source metadata is selected, not a full OSM mirror. Snapshot files/reports and backup remain local/ignored. General contribution concurrency/idempotency, durable photo retry, moderation and deployment remain later work.

## 32. Physical acceptance

**Pending, not passed:** consolidated [Nerul physical acceptance checklist](NERUL_PHYSICAL_ACCEPTANCE_CHECKLIST.md) covers Phases 5.5, 6, 7, 8 and 9. It includes environment/phone reachability, actual station/center accuracy, source/trust/unknown-offering display, search/filters/map handoff, real ≤35 m GPS, accurate report/history/current state, duplicate protection, permitted photo/gallery/retry, private history/account switching and real callback/token expiry. Historical user-reported login/session/map observations remain historical only.

## 33. Phase 9 completion

Source **100%**; offline fixture automation complete; defined real DB/migration checks complete; real retrieval complete; safe real import complete; real repeat idempotency complete; physical station verification **not performed**. **Phase estimate: 95%**, reserving 5% for consolidated field/device acceptance. Test counts are not the formula. Field failures can require further fixes.

## 34. Overall completion methodology

Continue ten equally weighted workstreams from Phase 8:

| Workstream | Phase 8 | Phase 9 | Evidence for change |
|---|---:|---:|---|
| Android client foundation | 0.80 | 0.80 | No new physical foundation evidence |
| Nerul mapping/discovery | 0.95 | 0.95 | Existing discovery maintained; field accuracy remains |
| Zero-cost local setup | 0.90 | **0.95** | Reproducible free data retrieval/offline import, target guard, backup/migration and preservation runbook now available |
| Authentication/profile | 0.85 | 0.85 | No new real auth acceptance |
| Availability reporting | 0.65 | 0.65 | Rules preserved; no field stock report |
| Community station mapping | 0.90 | **0.95** | Real initial mapped dataset plus stable external provenance/duplicate planning, without displacing community ownership |
| Geospatial verification | 0.75 | 0.75 | Spatial rules tested; physical locations unverified |
| Photographic evidence | 0.65 | 0.65 | No new field photo acceptance |
| Basic moderation | 0.00 | 0.00 | Deferred |
| Free cloud deployment | 0.00 | 0.00 | Deferred |
| **Total** | **6.45/10 = 64.5% → 65%** | **6.55/10 = 65.5% → 66%** | Capability increments only |

No credit is awarded merely for extra tests, physical tests not done, moderation or deployment. The remaining local/mapping fractions retain acceptance and reviewed-data limitations.

## 35. Phase 10 readiness and stopping point

**Engineering prerequisites are available:** importer, real pilot data, provenance, protected relationships, tests, Android build and local runbooks. No unresolved code/environment blocker is known. Physical acceptance of Phases 5.5–9 remains a separate checkpoint. **Stop here: Phase 10 was not started.** Next action is the user's consolidated Nerul field exercise; do not invent data, stock reports or evidence to fill states.
