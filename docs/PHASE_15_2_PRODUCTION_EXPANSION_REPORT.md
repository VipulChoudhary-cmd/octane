# Phase 15.2 · Production geographical expansion · 16 December 2026

## Live result

Production now serves **11 active stations** in the Nerul, Sanpada and Seawoods coverage area. Supabase holds **12 stations** including one previously inactive Indian Oil record. Before the import it held seven, six public. The eight-station development baseline included development seeds. Only the five reviewed additions were transferred. All existing UUIDs and visibility states were retained.

[Implementation d01f75b](https://github.com/synkline/octane/commit/d01f75bcaf07e5da8ccd0d9f592c586ee41bb3e4) was pushed to synkline/octane main and verified against the remote ref, following 0906387. The documentation commit is titled `added san and sea`. No generated files, private snapshots or credentials are part of the release.

[Render configuration deployment](https://dashboard.render.com/web/srv-dceni0mk1f9s73atditg/deploys/dep-dch68l40916s73a3jc8g) succeeded on the existing octane-nerul service with backend 2743734ca15e442859695be7a159c7cf7d345c12. Save and deploy reused the existing image. STATION_SCOPE_SOUTH changed from the default 19.015 to 19.009 and STATION_SCOPE_NORTH from 19.055 to 19.0685. Longitude remains 72.995–73.035. Only these two variables were added. No migration, client rebuild, privilege change or new service. The live policy description and some installed client labels still refer to Nerul. The numeric bounds and queries cover both new windows.

## Reviewed additions

© OpenStreetMap contributors, [attribution and ODbL](https://www.openstreetmap.org/copyright). See [Phase 15.1](PHASE_15_1_GEOGRAPHICAL_EXPANSION_REPORT.md) for approximate windows, source selection, metadata and local tests. The northern locations are on the Sanpada station and Turbhe approach. Confirm physical access and locality on site.

| Window | Name | Latitude, longitude | OSM | Production UUID |
|---|---|---|---|---|
| Sanpada | Mahavitaran charging station | 19.0671494, 73.0075344 | node/10827297703 | ef360869-3e14-447c-a7f4-be431ff56bba |
| Sanpada | Unnamed fuel station (OpenStreetMap) | 19.0680374, 73.0119486 | way/353425491 | d03e6cac-4b37-4897-a7f9-1b63e582a6db |
| Sanpada | Unnamed fuel station (OpenStreetMap) | 19.0682224, 73.0100582 | way/355436252 | 0185cebc-7ecb-4a98-9ab2-e5c9d575c1c4 |
| Seawoods | PowerGrid Charging Station | 19.0245243, 73.0135121 | node/9252505223 | 924d7227-1335-45bc-8a9e-d0051db3c11f |
| Seawoods | HP | 19.0132406, 73.013366 | way/814854103 | 05521d1a-c9a7-4e04-8a0b-f377cd874345 |

## Recovery point and database checks

- Before writes, the Phase 15 recovery helper adapted for revision 20261215_07 produced an encrypted octane schema archive under the private Octane_Backups directory, reference cloud-20261216T101030Z. SHA-256 a548e79ee85bc7a2a1dafe55d1a5fa7606c4d7f5da2ad0cb1a28f85e8fd03ae2. Authenticated decryption, inventory, full archive traversal and isolated PostGIS restore succeeded. All table counts matched. Only the disposable restore omitted 123 unsupported column attributes. Keep the passphrase separate. The dump covers application profiles and evidence references. Managed Auth identities, private object bytes and device favourites remain outside this dump and were untouched.
- The Phase 15.1 planner ran read-only against production using the original hash-checked 151.json. Seven candidates, five inserts, two exact existing matches (ways 353760954 and 353801958), zero conflicts, no product additions. No new Overpass retrieval.
- The development CLI guard remains intact. Applied the five reviewed rows from the import plan via the privileged Supabase SQL Editor in one transaction with advisory lock 91309, table locks, baseline and 100 m proximity guards, source primary keys and pre-commit comparison of all original station rows. Session-only staging dropped on commit. Added five unverified stations and five provenance records. No updates or deletes of existing data. A second read-only production plan found seven unchanged with zero inserts, updates, conflicts or fuel associations.
- Final totals include nine source records, 15 product associations, 10 reports, zero confirmations, nine images, 10 audit records and three profiles with one active admin. No role, evidence or availability writes.

## Live validation

[Production health](https://octane-nerul.onrender.com/api/v1/health) reported healthy, production, PostGIS available and database connected. Readiness passed. Auth settings returned 200. Anonymous admin stations, overview and current profile returned 401. The 10 km nearby query returned 11 distinct active stations, preserving all six original public IDs, names, coordinates, brands, addresses, verification states and product IDs. Both 2 km viewport samples returned four stations each. Each new site appeared in a 500 m query and was excluded by the available filter. All 11 detail reads worked. Public history returned eight reports and seven evidence entries. Private database totals include records outside these public responses.

The signed Phase 15 APK hash matched the release record and all three native libraries contained the production API URL. On RMX2001 the production package com.example.octane 0.2.0 ran over Wi-Fi with the local backend stopped and no ADB reverse mapping. The map populated from an initially empty view to 11 stations without clearing storage. The Sanpada cluster expanded to three pins. Mahavitaran opened with OSM attribution, unverified status and reporting disabled. The signed-in administrator dashboard showed PostGIS 3.3.7 and 11 active stations. The station editor opened at the imported coordinates and Manage fuel offerings displayed all nine Add offering controls. No production test submission or edit was made.

Mobile data was unavailable. No forced offline cycle, individual favourites audit, physical GPS verification, camera or live single, multi-fuel or admin submission was performed. Existing automated coverage includes reporting, offline reads and an isolated admin offering assignment. The production binary and verification rules are unchanged. To finish cellular checks, unplug USB, turn off Wi-Fi when mobile data is available, refresh the map, open both areas and check favourites. For offline recovery, revisit a previously loaded station offline, reconnect and refresh. No laptop, Docker or USB forwarding is needed for normal cloud use.

## Field workflow and rollback

1. Clear preferred product and availability filters. Unknown availability filters require an existing offering. The five new records have no offerings yet.
2. Visit each site and verify the name, pin, address and actual products or charger type. In Administration → Stations & availability, use Source details to distinguish unnamed sites. Use Edit station for confirmed metadata and Manage fuel offerings → Add offering for each confirmed product. Supply a reason. Offering assignment leaves availability unreported.
3. Refresh the station. For ordinary reporting disable administrative override and use a genuine in-range fix and actual observations. For an authorized remote update use administrative override and a reason. No status should be inferred from OSM.
4. If rollback is needed, first preserve a fresh snapshot and reconcile later reports and edits. Match the five UUIDs above with their OSM keys, then deactivate only affected new records using audited controls. Preserve all station IDs, products, references and history. Restore the old explicit latitude limits only after confirming no other active station depends on the expansion. Recheck readiness, inventory and historical detail. For corruption follow [the recovery guide](../BACKUP_AND_RECOVERY_GUIDE.md), restore in isolation and reconcile later writes and objects before any separate recovery decision.
