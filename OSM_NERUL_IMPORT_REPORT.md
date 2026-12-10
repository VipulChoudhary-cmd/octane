# Nerul OpenStreetMap import report — 2026-12-10

**Real retrieval and safe local import succeeded.** This is an engineering record of mapped candidates, not a count of operational fuel stations. © OpenStreetMap contributors, [ODbL/source information](https://www.openstreetmap.org/copyright), [ODbL license](https://opendatacommons.org/licenses/odbl/1-0/).

Retrieved **20:46:54 IST** (`2026-12-10T15:16:54.078282Z`), OSM base `15:15:21Z`, endpoint `https://overpass-api.de/api/interpreter`. One bounded query, no retries/instance rotation. Bbox **south 19.015 / west 72.995 / north 19.055 / east 73.035**, the configured approximate development rectangle. Query: nodes/ways/relations tagged `amenity=fuel`, `out meta center; out count;`, timeout 25 s, maxsize 16 MiB. Backend independently validated every center.

## Import decisions and outcomes

| Metric | Result |
|---|---:|
| Raw elements (excluding completion count) | 4 ways; 0 nodes; 0 relations |
| Valid station candidates | 4 |
| Malformed / out of scope | 0 / 0 |
| Proposed inserts / updates | 4 / 0 |
| Applied inserts / updates | 4 / 0 |
| Existing stations preserved | 4 |
| OSM-linked stations after apply | 4 |
| Potential duplicates / skipped duplicates | 0 / 0 |
| Unresolved import conflicts | 0 |
| Imported stations without known offerings | 3 |
| New fuel associations | 1 CNG |
| Final development station count | 8 |
| Repeated apply | 4 unchanged; 0 inserts/updates/associations |

## Actual imported candidates

All four have missing addresses and missing operator tags. Brand is retained only when supplied. No petrol/diesel is inferred from a name or brand. All use `source=OSM`, `is_verified=false`, `verification_status=COMMUNITY_ADDED`, `created_by=NULL`.

| OSM identity | Mapped name | Brand | Center latitude, longitude | Supported fuel mapping |
|---|---|---|---|---|
| [way/353760954](https://www.openstreetmap.org/way/353760954) | HP Petrol Pump | Missing | 19.0240854, 73.0219668 | Unknown offerings |
| [way/353801958](https://www.openstreetmap.org/way/353801958) | Hindustan Petroleum | Hindustan Petroleum | 19.0202719, 73.0284906 | Unknown offerings |
| [way/416021859](https://www.openstreetmap.org/way/416021859) | Mahanagar CNG station | Missing | 19.0345937, 73.0286864 | `fuel:cng=yes` → catalog CNG; availability UNKNOWN |
| [way/585033972](https://www.openstreetmap.org/way/585033972) | Indian Oil Petrol Pump | Indian Oil | 19.0457140, 73.0239708 | Unknown offerings |

Stable Octane UUIDs, in table order: `4044f5e8-e27c-4570-9e07-1534d9623440`, `b6b1aaa5-305e-44ba-ac80-a87d9bc530af`, `aa2ea340-3758-4726-a8b4-37969a658e97`, `3e59f3c9-52a5-4907-ace1-4b7209a87432`. Repeated apply retained these IDs. OSM versions are 2, 5, 4, 2 respectively. Selected tags/version/modification/import time are retained internally; unrelated OSM tags/editor identities are not in the application database.

The live response had no unsupported/ambiguous fuel tags. Missing fuel tags occurred on three candidates. All new offerings have no report time/freshness. Empty offerings remain discoverable without fuel filters; reporting is disabled until an accurate supported offering is established through later review. Way centers may differ from entrances; all physical verification remains pending.

## Existing seed review

| Seed (unchanged UUID suffix) | Closest returned OSM candidate | Distance | Finding |
|---|---|---:|---|
| Indian Oil Auto Care Centre (`...0001`) | way/353760954, HP Petrol Pump | 1160.55 m | No spatial identity match. Indian Oil branded candidate is 1620.38 m away |
| Bharat Petroleum LP Fuel Point (`...0002`) | way/353760954, HP Petrol Pump | 642.27 m | No matching BP brand/source identity established |
| HPCL Palm Beach Fuel Station (`...0003`) | way/585033972, Indian Oil Petrol Pump | 603.74 m | No spatial identity match. HP branded candidate is 2426.56 m away |
| Mahanagar Gas CNG Dispensing Station (`...0004`) | way/585033972, Indian Oil Petrol Pump | 1653.58 m | No spatial identity match. Named CNG candidate is 1762.71 m away |

All four are repository development examples with **unresolved physical identity**; this is separate from the **zero import conflicts**. No seed is certified real or synthetic by this import. Their historical VERIFIED flags remain intact and are not field evidence. No record was linked, merged, replaced, archived, deleted or reverified. Compare real locations and contributions before proposing a correction or archival; any destructive cleanup requires explicit user approval.

## Preservation and live verification

Development target `db:5432/octane`; backup `.local/backups/phase9-before.sql` (23,403 bytes), taken before migration/import. Additive migration `20261210_03` passed on the isolated test DB, populated historical clone and development. Full-row hashes preserved every existing business row and the availability-view definition.

| Data | Before | After |
|---|---:|---:|
| Stations / offered-fuel pairs | 4 / 12 | 8 / 13 |
| Users / catalog fuels | 1 / 9 | 1 / 9 |
| Reports / report items / images | 0 / 0 / 0 | 0 / 0 / 0 |
| OSM provenance identities | 0 | 4 |

Two repeated applies produced zero writes; source-row hashes, including import timestamps, were identical. Existing personal contributions were not reassigned. The production dataset has no reports/images; populated preservation and account statistics were separately tested in isolated PostGIS fixtures.

Read-only running-API checks passed: **38** existing health/catalog/details/history/evidence/auth groups and **28** import-specific groups for search, every imported details/history/gallery, unverified/verified filters and all nine catalog fuel filters. These overlap and are not unique endpoint counts. No synthetic availability/report/photo was written to development.

## Reproducible artifacts and commands

Ignored local artifacts:

- [Raw response snapshot](backend/data/osm/nerul-2026-12-10.json), SHA-256 `FA18A68A1CBAF73CEC7D9AC32E34E070824000FB9B4980179806033EDEF16FD9`.
- [Pre-apply JSON plan](backend/data/osm/nerul-dry-run.json) and [human plan](backend/data/osm/nerul-dry-run.md).
- [Applied JSON report](backend/data/osm/nerul-applied.json) and [human report](backend/data/osm/nerul-applied.md).
- [Repeat JSON report](backend/data/osm/nerul-repeat.json) and [human report](backend/data/osm/nerul-repeat.md).
- Preservation hashes: `backend/data/osm/before-phase9.json`, `after-import.json`, `after-repeat.json`, `historical-before.json`.

The raw snapshot/reports are local execution evidence, intentionally ignored. Synthetic fixtures and this human report are intended for future source review/commit; no commit was made. To repeat offline:

```powershell
docker compose exec -T backend python -m scripts.import_osm_stations --input data/osm/nerul-2026-12-10.json --dry-run --report-prefix data/osm/review
docker compose exec -T backend python -m scripts.import_osm_stations --input data/osm/nerul-2026-12-10.json --apply --expect-database octane --report-prefix data/osm/repeat-review
docker compose exec -T backend python -m tests.phase9_live_smoke
```

The snapshot can reproduce this observed dataset locally; another later Overpass request may legitimately differ. Respect the [Overpass operator's shared-service guidance](https://dev.overpass-api.de/overpass-doc/en/preface/commons.html). No cloud publication or definitive ODbL compliance claim is made. Full implementation, licensing considerations, limitations, tests and command log: [Phase 9](PHASE_9_IMPLEMENTATION.md). Next checkpoint: [physical acceptance](NERUL_PHYSICAL_ACCEPTANCE_CHECKLIST.md).
