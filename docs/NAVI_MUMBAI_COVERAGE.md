# Navi Mumbai OpenStreetMap coverage

Implemented locally on 20 December 2026. MapLibre and the existing free map tiles
remain in use; no Google API key or paid service is needed.

The operational envelope is **18.93–19.19 N, 72.97–73.18 E**. It covers the
Airoli, Ghansoli, Kopar Khairane, Vashi, Turbhe, Sanpada, Juinagar, Nerul,
Seawoods and Belapur corridor, plus Kharghar, Kamothe, Kalamboli, Taloja, Ulwe
and Panvel. It is an approximate rectangle, including boundary fringes, not a
municipal polygon. Locality windows overlap and do not establish ward membership.
The entire regional rectangle is queried by `--area navi-mumbai` so gaps between
the smaller locality windows are included. The backend uses the expanded limits
for station creation/editing, nearby discovery, details and public history.

The Flutter coverage camera centres on 19.06 N, 73.065 E at zoom 10.5. GPS-based
nearby searches retain the 5 km default; choose a larger radius or browse the map
to see other localities. Existing viewport loading and clustering remain in use.
Clear fuel/availability filters to see stations with unknown offerings.

## Local import result

One bounded request to the configured Overpass endpoint completed at
2026-12-20 14:25:54 UTC, OSM base 14:24:35 UTC, with a matching completion count.
It retrieved 57 fuel/charging features (nodes, ways and relations). Results:

| Outcome | Count |
|---|---:|
| Existing local stations retained | 4 |
| New unverified stations | 45 |
| Total local stations after import | 49 |
| Ambiguous source records skipped for review | 12 |
| New explicitly documented fuel associations | 13 |
| Existing station/source rows updated | 0 |
| Synthetic availability reports created | 0 |
| Replay inserts/updates/new offerings | 0 |

The local database in this workspace had four stations, unlike the larger
historical development instance in Phase 15.1. Counts above reflect the database
actually inspected and updated here. All existing rows and the availability view
were verified against pre-import fingerprints. A pre-migration backup is saved at
`.local/backups/before-navi-mumbai.dump`. The database was upgraded from
`20261210_04` to the existing head `20261215_07`; no new migration was required.

The 12 skipped records form six proximity groups: Mahanagar Gas nodes
5290060921/13375382477; Tata Power/HP nodes 10285393622/10285393623;
Jio-BP node 10285406628/Reliance way 353762827; Hindustan Petroleum/Bharat
Petroleum nodes 12888531910/12888531911; Indian Oil node 13299105333/way
353826265; unnamed ways 353823884/353823887. Proximity may mean duplicate
mapping or distinct adjacent facilities. None were merged or silently discarded
from the review report. Resolve identity/location independently before import.

OSM listings are incomplete and may be outdated. Inclusion does not establish
government registration, operating status, field verification or current stock.
Only explicitly mapped catalog products/connectors are imported; all availability
starts UNKNOWN. Existing verification and reporting GPS rules are unchanged.

## Repeatable workflow

From the root, start the local services. Existing configured environments must
update all four `STATION_SCOPE_*` settings to the envelope above; old explicit
environment values override code defaults. Do not replace an existing `.env`.
Back up before applying changes to an existing database.

```powershell
docker compose up -d db backend
docker compose exec -T backend alembic upgrade head

# One bounded fetch, reusable offline. No database connection or writes.
docker compose exec -T backend python -m scripts.import_osm_stations --area navi-mumbai --fetch-only --snapshot data/osm/navi-mumbai.json

# Preview, then inspect the JSON/Markdown candidate decisions.
docker compose exec -T backend python -m scripts.import_osm_stations --area navi-mumbai --input data/osm/navi-mumbai.json --dry-run --report-prefix data/osm/navi-mumbai-review

# After reviewing and backing up the local target, apply safe additions.
docker compose exec -T backend python -m scripts.import_osm_stations --area navi-mumbai --input data/osm/navi-mumbai.json --apply --expect-database octane --report-prefix data/osm/navi-mumbai-applied

# Offline replay should propose no more writes for imported identities.
docker compose exec -T backend python -m scripts.import_osm_stations --area navi-mumbai --input data/osm/navi-mumbai.json --dry-run --report-prefix data/osm/navi-mumbai-replay
```

Always include `--area navi-mumbai` for the insert-only workflow. Individual
locality names are also available through `--help`. Source type/ID and spatial
duplicate checks protect identities; potential duplicates are skipped. The CLI
uses a transaction and the existing shared station-write lock. It cannot apply
to production. Exit **2** means review is needed, **1** means failure, **0** means
success without skipped records (PowerShell/Docker may surface code 2 as a
nonzero command result). Do not refetch in a loop or rotate endpoints to evade
rate limits. Import snapshots and detailed reports remain ignored local evidence.

## Verification and release status

- Full backend suite: **385 passed**, using isolated `octane_expansion_test`,
  synthetic authentication configuration and real PostGIS. One existing
  Starlette deprecation warning. Tests cover all newly requested areas, geographic
  exclusion, insert-only replay, duplicate handling and public discovery.
- Public HTTP checks: all **45** additions passed detail, trust, UNKNOWN stock
  and 100 m discovery checks. A 50 km regional query returned all **49** stations
  without truncation. The public station policy exposes the new bounds.
- Flutter: **147 tests passed**. Analysis has no errors or warnings and reports
  36 informational Material import deprecations under the installed Flutter
  3.50 prerelease SDK. Dependencies were restored for validation; the committed
  lockfile and declared dependencies remain unchanged.
- Production was subsequently updated under explicit owner authorization:
  **36 additions**, **51 active stations**, all existing public IDs preserved.
  See the [production rollout](NAVI_MUMBAI_PRODUCTION_ROLLOUT.md) for the targeted
  encrypted backup, rehearsal, transaction guards and live HTTP checks.
  The existing APK reads these stations through the same API. Rebuilding the
  mobile app is only needed to ship the changed initial camera and labels;
  native device/field acceptance has not been performed here.

Station data: © OpenStreetMap contributors,
[source and attribution](https://www.openstreetmap.org/copyright),
[ODbL 1.0](https://opendatacommons.org/licenses/odbl/1-0/).
Keep the app's existing OSM attribution and observe ODbL requirements when
distributing the derived station database.
