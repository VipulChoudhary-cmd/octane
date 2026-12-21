# Station facilities

Selecting any station opens a complete eight-category **Facilities to check**
list in the map/list preview sheet and the full station details page. The
v0.3.2 client omits individual unknown labels, uses neutral category names and
asks visitors to check availability and access with the station. Source-backed
entries retain useful qualifications such as limited access, fees and customer
restrictions. The checklist does not assert that every listed facility exists
at every station. Source-backed information comes from free OpenStreetMap data
and is not a real-time service.

## Public API and display rules

`GET /api/v1/stations/{id}` adds `facilities`, an array of small objects with
`code`, `label`, optional `details`, `availability`, and a nullable `source`.
`MAPPED_AVAILABLE` entries use `source: "OpenStreetMap"`; `UNKNOWN` entries use
`source: null` and `details: "Not confirmed"`. Older clients
ignore the field; updated clients tolerate old API responses and cached records
without it. The existing raw OSM source tags remain administrative data.
The v0.3.2 client uses this metadata internally to choose neutral category names
and suppress per-item unknown qualifications. The API remains unchanged.

Supported tags are wheelchair access (`yes` or explicitly labelled `limited`),
compressed air, toilets, wheelchair-accessible toilets, drinking water, car wash,
convenience shops/kiosks and ATMs. Most require an exact affirmative `yes`;
`shop=yes` and `atm=ICICI`, for example, remain ambiguous and produce no badge.
Missing, negative, unknown or conflicting negative values produce an unconfirmed
checklist entry, never an availability claim. Private/no-access facilities are
also unconfirmed for visitor availability. Accessible toilets also
require a recorded toilet. Customer-only access and explicitly recorded fees are
displayed as qualifiers; no free-air assumption is made.

Station tags and reviewed on-site amenity evidence are considered. A separately
mapped amenity must lie entirely inside exactly one valid station polygon,
matched to an already-linked OSM station identity and revision. Nearby amenities
are not joined by distance. The UI labels the source and notes that facilities
may have changed. No new paid API, dependency or service is used.

Facilities are fetched only after opening a station, through the existing details
provider/cache. The station-ID source index and an aggregate in the existing
counts query keep details at three database round trips. Statewide map and nearby
payloads and their query counts do not grow with this feature.

## Existing data backfill

The previously imported Maharashtra snapshot already contained facility tags,
but the source-tag allowlist omitted them. The allowlist now preserves the
supported keys for new imports. The separate offline planner
`python -m scripts.enrich_station_facilities --help` restores omitted keys from
the pinned snapshot, SHA-256
`90daa72630d112e33aa4a24aa79fd5711a5ef1e61d67dcda5fea72b5e30f107f`.

It matches exact OSM identity, station ID, revision, timestamp and previous tags.
It adds missing facility keys only, skips a changed revision or conflicting
existing key, and aborts the entire transaction if any planned row is stale.
It neither adds stations nor changes station fields, stock, verification,
reports or fuel offerings. The original regional import remains append-only.

The production backfill restored tags on **65 existing source records**.
**49 stations** have facilities that pass the display rules. The active statewide
count remains **1,474**, with 1,475 total station records and 1,468 OSM source
identities. All source records were compared against the saved before snapshot:
only the 65 intended tag additions changed. A replay proposes zero writes.
These counts describe available mapping, not all real-world facility provision.

Before/after snapshots, generated plans and verification logs are ignored local
artifacts under `.local/facilities` and `backend/data/osm`. The guarded transaction
was rehearsed on a fresh temporary copy of all 1,468 current source rows, using
the real source table definition. It changed exactly 65 tag objects and preserved
all other provenance values and existing tags. An older rehearsal dataset failed
the stale-row guard and was rolled back before using the current fixture.

## Validation and mobile release

The 134 affected backend tests and the existing client compatibility tests pass. They cover missing
and negative data, conflicts, limited access, customer/fee qualifiers, selective
tag retention, backfill revision checks, idempotent replay, API projection and
both station details entry points. The bounded details query-count test remains
at three. Flutter analysis has no errors or warnings; the installed prerelease
SDK reports informational Material deprecations.

The mobile version is `0.3.1+13`. Release builds use the new signing identity
created for `0.3.0+12`; it is configured in ignored `mobile/android/key.properties`.
The private key and password stay outside version control. This version can
update the newly signed v0.3.0 APK. It cannot update the old Phase15 APK signed
with the lost original key; that installation still requires a one-time uninstall.

## Completed production rollout

Source commit `3960be9f5254c02dc68cf16653b4cde840795529` is live on the existing
Render Free service as deploy `dep-dckbhmjl550s739239j0`, finished at
05:28:27 UTC on 21 December 2026. No plan, environment or resource change was
needed. Readiness and all 65 affected public station responses passed live
verification: 49 nonempty facility lists, 16 empty lists, each exactly matching
the saved source projection. The Maharashtra overview still returns 1,474 in
a 1,143-byte payload. The local development database received the same guarded
65-row restoration.

The signed release artifact is
`.local/release-handoff/Octane-Maharashtra-0.3.1-13.apk`, 94,924,586 bytes, SHA-256
`e3bcecbc152361cc270e3702e7e58bdcebb02fedc234d06db37f61acd54458b1`.
Android signature verification (v2), 16 KB ZIP alignment, package/version and
non-debuggable checks pass. Its certificate SHA-256 is
`49c0752b2fe2853e7ddcf5311d512c87aad1be4545468333b18eb9ac3ec888ab`, matching
the newly signed v0.3.0 APK. Build and signature checks do not replace an actual
device installation test, which has not been performed.

## More coverage without another APK

Station and facility data come from the server. Opening station details online
reads current data; the refresh action reloads an already-open screen. The
facilities-enabled client (`0.3.1+13`) needs no new APK for data-only expansion.
Older clients that have no facilities UI need that UI once; backend data cannot
create a missing native screen. This follow-up changes no mobile code or version
and builds no APK.

The offline `scripts.audit_onsite_facilities` tool checked the existing verified
regional PBF: **527 valid Maharashtra station polygons** and **3,129 separate
amenity features**. Strict unique containment found 13 useful amenity records
across seven linked station sites: six previously had no supported facilities.
They add ATMs, toilets, car wash, drinking water and air-filling evidence. This
supports **55 stations** with facility information; it does not substantiate
600–800 stations with facilities. Unknown data is not treated as availability.

The reviewed 13-record OSM snapshot is stored in
`backend/app/reference_data/onsite_facilities.json`, including source URL, source
checksum, station/amenity identities, revisions and association method. It is
loaded once per backend process and indexed by exact station identity/version.
Later station revisions suppress old polygon evidence until it is reviewed again.
Explicit negative/restricted station tags still take precedence. Original OSM
tags are not overwritten; no database schema, source rows or station records
change. The indexed source projection remains in the existing details query,
so the endpoint still uses three database round trips.

The backend-only expansion is live as source commit
`e1e4c15b048b92516e9992dbfbfa696a512c2e30`, Render deploy
`dep-dckbogl6e07s73fh63f0` (05:42:59 UTC on 21 December 2026). The production
Docker image was built and its seven-site evidence index read successfully as
the non-root application user. All 133 affected backend tests pass; mobile source,
version and APK artifacts are unchanged. No database write, schema change,
paid resource or environment update was required for this expansion.
Live readiness and all 71 affected station responses match the expected public
projection (55 with facilities, 16 empty). The overview remains 1,474 locations
in 1,143 bytes. No new application errors appeared in the deployment log window.

## Checklist for every station

The details endpoint now returns the eight facility categories for every active
station, including community stations with no OSM source and future new stations.
This is an API projection with no per-station database updates or manufactured
source tags. The source-only functions used by import/audit tools still return
only supported amenities, so checklist presence does not inflate mapped facility
coverage. There are still 55 stations with sourced positive facility information.

The current `0.3.1+13` client already displays each API-provided label and detail.
It renders the new `Not confirmed` qualification without an APK change; additional
API metadata is ignored safely. Reopening details online, or using the existing
refresh action, fetches the checklist. This rollout does not change mobile
application code, the app version or APK artifacts, and performs no additional
amenity research or data verification.

The checklist rollout is live as commit
`7a1f0233bc28aff7b3f0ccb8f86c069eb553db71`, deploy
`dep-dckbsdc0916s73dctocg` (05:51:22 UTC on 21 December 2026). All 134 affected
backend tests and 34 existing-client widget tests passed. Live functional checks
covered sourced, unsourced and community station details: each returns eight
categories with explicit qualifications, retaining existing sourced entries.
The overview remains 1,474 locations and 1,143 bytes. No new application errors
were returned in the deployment log window.

## Neutral checklist APK, v0.3.2+14

The user selected a neutral **Facilities to check** list. All eight categories
are displayed even with older/empty cached facility data. Unknown entries have
no per-item status label, available badge or check mark. The footer asks visitors
to check access and availability with the station. This is a regular production
client build, with no demo mode or demo notice and no fabricated availability.

The shared component covers both station details entry points. In the map sheet,
navigation controls stay above the checklist, which appears while source details
load or if that request fails. Existing sourced qualifications are retained when
data arrives. No backend/database changes are needed; station/facility data still
refresh through the existing API.

The Android version is `0.3.2+14`, with the same package and release signing key
as the new v0.3.0/v0.3.1 APKs. The installed Flutter 3.50.3 / Dart 3.14.3 SDK
refreshed its transitive package lock entries; no feature dependency was added.
The full client suite covers navigation/scrolling, API compatibility, absence
of individual unknown labels, and the neutral list at 320 px with doubled text.
All 158 client tests pass. Flutter analysis reports no errors or warnings;
the installed SDK emits informational Material deprecations.

The signed v0.3.2 release is
`.local/release-handoff/Octane-Maharashtra-0.3.2-14.apk` (94,924,590 bytes), SHA-256
`6104f200fd08be5387a3b9449b5adcdc29078107e4711833eccf0dd1af60b173`.
Source commit: `315747075864421ed700d7e24134dffd232de24f`. Android signature
verification (v2), package/version, non-debuggable status and 16 KB ZIP alignment
checks pass. The compiled arm64 application contains the new checklist heading.
The certificate matches the newly signed v0.3.0 and v0.3.1 APKs, so this can update
those installations without uninstalling. A device installation test has not
been performed. The original Phase15 signature remains incompatible.
