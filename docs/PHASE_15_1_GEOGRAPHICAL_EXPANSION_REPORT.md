# Phase 15.1 · Sanpada and Seawoods · 16 December 2026

## Local result

Development PostGIS at db:5432/octane, revision 20261215_07, went from **8 to 13** active stations. The original Nerul envelope covered 19.015–19.055 N and 72.995–73.035 E, including part of Seawoods. It contained four development seeds and four OSM stations. The service envelope now spans 19.009–19.0685 N with longitude unchanged. It governs discovery, history and station edits. The Nerul camera anchor stays in place. No account, verification, stock or reporting policy changed.

| Import window | Latitude N | Longitude E | Found | Existing | Added | Conflicts |
|---|---|---|---:|---:|---:|---:|
| Sanpada | 19.055–19.0685 | 73.002–73.018 | 3 | 0 | 3 | 0 |
| Seawoods | 19.009–19.027 | 73.007–73.029 | 4 | 2 | 2 | 0 |

These are approximate service windows. The wider Overpass survey located [Sanpada](https://www.openstreetmap.org/node/5449635141), [Sanpada Village](https://www.openstreetmap.org/node/619082165), [Seawoods East](https://www.openstreetmap.org/node/5449635144) and [Seawoods West](https://www.openstreetmap.org/node/5655392145). The Sanpada window ends south of Turbhe Village and north of Juinagar and omits the eastern Reliance CNG site at 73.023107 E. The southern window includes Darave and Karave approaches and ends west of Belapur Village. No official ward assignment is implied. Verify the Sanpada railway/highway fringe and the PowerGrid location in the field.

© OpenStreetMap contributors, [source and attribution](https://www.openstreetmap.org/copyright), [ODbL 1.0](https://opendatacommons.org/licenses/odbl/1-0/). Retain attribution and ODbL terms when sharing the derived data. Overpass at maps.mail.ru/osm/tools/overpass/api/interpreter returned two nodes, five ways and zero relations at 09:53 UTC, OSM base 09:50:36 UTC. The main endpoint was overloaded and another mirror returned an error. Only the validated result with matching completion count was used.

| Area | OSM element | Display name | Latitude, longitude | Decision and metadata |
|---|---|---|---|---|
| Sanpada | [node 10827297703](https://www.openstreetmap.org/node/10827297703) | Mahavitaran charging station | 19.0671494, 73.0075344 | Added, English name, Delta, operator Mahavitaran, Pudhari substation |
| Sanpada | [way 353425491](https://www.openstreetmap.org/way/353425491) | Unnamed fuel station (OpenStreetMap) | 19.0680374, 73.0119486 | Added, fuel, no brand or operator |
| Sanpada | [way 355436252](https://www.openstreetmap.org/way/355436252) | Unnamed fuel station (OpenStreetMap) | 19.0682224, 73.0100582 | Added, fuel, no brand or operator |
| Seawoods | [node 9252505223](https://www.openstreetmap.org/node/9252505223) | PowerGrid Charging Station | 19.0245243, 73.0135121 | Added, operator PowerGrid |
| Seawoods | [way 814854103](https://www.openstreetmap.org/way/814854103) | HP | 19.0132406, 73.013366 | Added, Hindustan Petroleum |
| Seawoods | [way 353760954](https://www.openstreetmap.org/way/353760954) | HP Petrol Pump | 19.0240854, 73.0219668 | Exact existing source retained |
| Seawoods | [way 353801958](https://www.openstreetmap.org/way/353801958) | Hindustan Petroleum | 19.0202719, 73.0284906 | Exact existing source retained |

No addresses or specific catalog products were documented for these seven features. Both chargers have public access and fee tags but no AC/DC socket evidence. Five new unverified stations have empty offering lists and no reports. Clear preferred fuel and availability filters to see them. Check names, access, pins (way centres can differ from entrances), address, the two unnamed sites about 200 m apart and each product or connector on site. An admin must complete required locality fields when editing metadata and add confirmed products through station fuel management. Until then, reports are disabled for these stations. Added products start UNKNOWN. Use genuine GPS and evidence for ordinary reports.

## Repeatable local workflow

From the project root with the existing development overlay running, confirm development and db:5432/octane first. Back up locally. Run the following PowerShell commands with fresh report names for a new review.

~~~powershell
$areas = '--area','sanpada','--area','seawoods'
docker exec -e OSM_OVERPASS_ENDPOINT=https://maps.mail.ru/osm/tools/overpass/api/interpreter octane_backend python -m scripts.import_osm_stations @areas --dry-run --snapshot data/osm/review.json --report-prefix data/osm/preview
# Inspect JSON and Markdown before applying the same snapshot.
docker exec octane_backend python -m scripts.import_osm_stations @areas --input data/osm/review.json --apply --expect-database octane --report-prefix data/osm/applied
docker exec octane_backend python -m scripts.import_osm_stations @areas --input data/osm/review.json --dry-run --report-prefix data/osm/replay
~~~

Add a south/west/north/east entry to AREAS in backend/app/services/osm_import.py for future localities and ensure it fits the service envelope. Named windows share a single Overpass union and insert-only plan. Returned centres are checked again. Exact type/ID matches stay untouched. The 100 m geography check covers all stations including inactive records and compares incoming pairs. Names, brand/operator, address and distances support review. No proximity merge. Exit 2 means skipped records require inspection, exit 1 means failure. Observe Retry-After and retry manually after service errors. Never use a failed or partial response. The legacy no-area workflow permits provenance updates, so always specify both areas for this expansion.

Private local files include .local/backups/before151.dump and backend/data/osm/{before151,151,151dry,151apply,151repeat}.json. Snapshot 151.json SHA-256 is 05ab4df5689fc885fdeb73d9191f1a0e33f4e2d3b8638d29a8c20011e06c820d. Keep raw editor metadata private.

## Verification

- Preview proposed five inserts, two unchanged and zero invalid, ambiguous or duplicate candidates. Apply wrote five stations and five source links. Second apply found seven unchanged, zero writes. Baseline row hashes matched for stations, OSM sources, four profiles, nine fuel types, 13 offerings, six reports, six items and one image. Availability view definition matched. No evidence, favourites, confirmations or audit operations were issued by the importer.
- Local HTTPS checks found all five in 500 m searches, detail and authenticated admin provenance lists. All had empty history and none matched petrol. At 2 km the Sanpada and Seawoods viewport queries returned 3 and 7 rows (1,163 and 4,081 bytes including neighbouring stations). A 10 km fetch returned 13 rows, 6,876 bytes, no truncation. A local EXPLAIN ANALYZE for the 2 km Sanpada predicate used idx_fuel_stations_location in 6.3 ms. Single observations only. Existing 200-row viewport cap, debounce, 48-radius clustering through zoom 13 and ID-keyed public cache remain sufficient for five additional points. Refresh online before relying on offline reads.
- 373 backend tests passed on isolated octane_phase6_test, one Starlette deprecation warning. Includes an outer-rollback admin edit and product addition, no report generated, and replay with changed source tags. Existing reporting tests cover ordinary submission and rejection of unoffered products. 147 Flutter tests passed and analysis was clean. No field submission performed.

## Android verification

Installed the existing separate Octane Local 14.5 APK on RMX2001 over USB and connected it to development via reverse TCP 18443. The map reported 13 stations and rendered clusters of 3, 5 and 5. Tapping the northern cluster showed one pin and a pair, then three separate pins around the Sanpada railway and highway corridor. An unnamed station sheet showed unverified OSM attribution, unknown offerings and correctly disabled reporting. The old coverage banner still says Nerul. Screenshots stay private under .local/phone14/screens (wide151, north151, three151, new151). The southern sites passed individual API checks. No device-side admin writes, field reporting, frame-time benchmark or production APK changes were performed. Reconnect using .local/phone14/Connect.cmd with the local stack running.

## Production procedure · approval pending

Phase 15 was already deployed. GitHub origin main returned 0906387, the documentation follow-up to the recorded Render release 2743734. The existing manual Docker service octane-nerul returned healthy production PostGIS and the old scope. Public 10 km reads showed six stations including both existing Seawoods IDs. The Phase 15 report records Supabase private schema octane at 20261215_07 and zero production admins. Private settings, roles and live revision must be reconfirmed before deployment. No live admin grant was attempted.

1. After approval, record current Render release, scope variables, schema revision, all station/source IDs and dependent counts. Follow BACKUP_AND_RECOVERY_GUIDE.md for a fresh encrypted application dump, checksum and isolated restore verification. Preserve Auth and private object references separately. Rehearse against that restore. No migration is needed.
2. The deployed backend already reads STATION_SCOPE_SOUTH and STATION_SCOPE_NORTH. Set them to 19.009 and 19.0685 on the existing Render service, retain 72.995–73.035 longitude and allow the configuration restart. Confirm /ready, /api/v1/health and /api/v1/fuel-types station_creation_policy. No binary deployment, Git commit/push or APK build is required for functionality. A later approved source release can ship the new defaults, CLI and wording. Phase 15 APK 0.2.0+11 still uses Nerul in some labels.
3. Use the hash-checked snapshot above. On a privileged connection with search_path octane,extensions, run the reviewed backend plan_import with both areas in a read-only transaction. Require exactly the five new identities listed above, the same two unchanged sources, no conflicts, updates or new offerings. Recheck all live stations including hidden ones. Halt on drift. Do not use the empty-pilot stations_transfer command or relax the development CLI guard.
4. In one approved maintenance transaction, acquire station_write_lock and LOCK TABLE fuel_stations IN SHARE ROW EXCLUSIVE MODE as in execute_import. Recompute and assert the same plan under lock, call persist_plan once and record the resulting UUIDs and source identities. Verify only five new station/source pairs, unchanged old row hashes and zero new reports or products before commit. Repeat read-only planning for zero inserts. Keep the manifest for rollback.
5. Check nearby and detail reads around both centres, unfiltered pins, product exclusions, admin access and history. Eleven public stations are expected only if the six-station baseline holds. An owner-authorized administrator is required to configure products before reporting. Never promote an account implicitly.
6. To roll back, disable only the five manifest UUIDs through audited station visibility controls after matching source IDs. Preserve associations, reports, favourites and audit history. Restore earlier Render limits only if no other stations depend on the expanded scope. Recheck health and old station history. For unexpected corruption reconcile the verified isolated backup with subsequent writes before any separately approved recovery. Never replace the live database wholesale.
