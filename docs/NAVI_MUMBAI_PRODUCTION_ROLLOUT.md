# Navi Mumbai production rollout · 20 December 2026

The owner authorized this production expansion. The existing Render Free service
`octane-nerul` and Supabase Free project `Octane` were retained. No new services,
subscriptions, account roles, public database access or API credentials were created.

## Database result

The live database at revision `20261215_07` had 16 stations (15 active), nine OSM
identities, 25 fuel offerings, 19 reports and 15 image records. The regional OSM
snapshot contains 57 features. Rechecking all live stations, including inactive
ones, proposed 36 inserts, nine exact identities to preserve and 12 proximity
conflicts to skip. Production differs from the four-seed local database; local
station UUIDs were not copied into production.

The committed transaction added **36 unverified stations**, **36 source links**
and **12 explicitly mapped fuel associations**. Totals are now **52 stations,
51 active**, **45 OSM sources** and **37 offerings**. No availability was invented.
Existing station/source/offering rows were compared exactly before and after the
inserts. Full row fingerprints for users, fuels, reports, report items, images,
receipts, suggestions, audit and confirmations matched after commit.

The import acquired the existing station advisory lock `91309` and table locks,
recomputed proximity and external-identity decisions within the transaction, and
required the exact reviewed 36 source identities and 12 offerings. Schema/baseline
drift or a changed candidate set would have aborted the transaction. The same SQL
was rehearsed successfully against a new isolated local PostGIS database restored
with the affected tables; creator UUIDs referenced isolated placeholder users,
without copying account/contact data. The live schema was not migrated.

An encrypted logical snapshot of the three affected tables, view definition,
revision, previous limits and untouched-table fingerprints is saved locally at
`.local/production-navi-mumbai/before-import.dpapi`. Encryption is bound to the
current Windows user via DPAPI; the decryption round trip was verified. SHA-256:
`F5EFB23DD3B796688CBDD6D9EF68BADB427D6122FD8509A17925F9734C9E559F`.
This is a targeted pre-import backup, not a full database/Auth/photo-object backup.
The committed UUID/source manifest is
`.local/production-navi-mumbai/committed-stations.json`; do not replace the live
database with the local rehearsal database.

Repeating the read-only candidate plan found **45 unchanged**, **12 conflicts**
and **zero further inserts**. See the coverage report for unresolved source groups.
No existing community duplicates were merged or removed.

## Render rollout

The four service-level environment variables were merged with existing settings:

| Variable | Before | After |
|---|---:|---:|
| `STATION_SCOPE_SOUTH` | 19.009 | 18.93 |
| `STATION_SCOPE_NORTH` | 19.0685 | 19.19 |
| `STATION_SCOPE_WEST` | 72.995 | 72.97 |
| `STATION_SCOPE_EAST` | 73.035 | 73.18 |

Existing keys, secrets, Free plan and repository configuration were preserved.
The existing Blueprint is paused with auto-sync off; service-level variables are
the production source of truth for these limits. Blueprint omission preserves
these overrides. A later infrastructure update must retain the wider limits.

The environment update triggered one deploy, `dep-dcjujmc0916s73c49adg`, using
the confirmed remote main revision `433788c6c0e98cad43f9ed39e8947ba13f5d752d`.
No source commit or push was needed. The existing backend supports these limits;
the local camera/default changes are not part of this deployment.

The deploy reached **live** at **14:46:02 UTC**. Post-deployment public HTTP
verification confirmed `/ready` returns true and the fuel catalog exposes all
four expanded bounds. A 50 km regional query returned **51 active stations**
without truncation and retained every previous public station ID. Each of the
**36 additions** passed detail and 100 m nearby discovery checks, was unverified
with OSM source attribution, had zero reports/evidence and exposed only UNKNOWN
fuel availability. The local verification artifact is
`.local/production-navi-mumbai/live-verification.json`.

## Recovery and mobile behavior

If a new source identity proves incorrect, use the committed manifest to identify
only its new UUID and disable it through the existing audited visibility controls.
Preserve any reports or associations added subsequently. Do not bulk restore or
delete stations. Restoring the previous coverage settings would hide the wider
region and should be considered only after checking newer contributions.

Existing live app installations receive the additional stations through the same
API. Refresh online, clear fuel/availability filters to see unknown offerings,
and zoom out/pan or choose a larger Nearby radius. The GPS search default remains
5 km. Shipping the changed initial camera and labels requires a later APK build;
none was built or installed during this rollout. No native-device or field
verification was performed.

Station data: © OpenStreetMap contributors,
[ODbL/source information](https://www.openstreetmap.org/copyright).
