# Maharashtra EV charging — Android v0.3.5+17

Android v0.3.6 expands coverage using additional directories and source credits.
See [directory expansion and current data](EV_DIRECTORY_EXPANSION.md). The 66-site
rollout below is retained as the historical first EV release.

Map and Nearby now have separate **All stations / EV charging** chips. EV
charging sites use an EV marker and the same station details, favourites,
in-app route, foreground voice navigation and automatic rerouting as fuel
stations. Booking is deferred; no reservation, payment or live-slot API exists.

## Public API and client behavior

`GET /api/v1/stations/map` and `/stations/nearby` accept `ev_only=true`.
Classification includes explicit OSM charging amenities, positively mapped
supported connector tags and active electric-product associations. A charger
without any known connector/product still appears in the EV filter.

Station responses/details add `is_ev` and nullable `charging` metadata:
connector label/type, mapped socket count and power in kW where unambiguous,
plus mapped opening hours, access, fee and network when present. Missing,
negative, conflicting or ambiguous connector values do not become invented
counts or ratings. Socket counts are not simultaneous charging capacity or
live availability. The client displays access restrictions and explains when
connector information is absent. OSM data does not guarantee vehicle compatibility.

No schema migration, paid API, new runtime dependency or larger hosting plan
is required. Metadata comes from existing selected OSM provenance. Public
responses do not expose raw tags, editor identities or administrative records.
Station/provenance tags are batch-read within the existing bounded station
query; nearby discovery still uses two SQL round trips without fuel validation.
State overviews keep bounded grid groups and no per-station metadata downloads.

`coverage_total` remains the unfiltered statewide count; `ev_coverage_total`
is a separate stable EV total. `area_count`/groups describe the matching window.
The mobile request/cache key includes the EV filter, cancels superseded reads
and discards late results. Groups for the previous station type are hidden during
a filter transition. Cached public station data retains EV metadata, and Nearby
offline filtering excludes fuel-only rows. Offline coverage remains partial.

## Dataset and append-only import

The checksum-verified 19 December 2026 Maharashtra OSM snapshot already used by
the project contains 77 charging features. It uses the complete Maharashtra
administrative boundary, including Vidarbha, rather than a Navi Mumbai window.
Snapshot SHA-256:
`90daa72630d112e33aa4a24aa79fd5711a5ef1e61d67dcda5fea72b5e30f107f`.
Source, Geofabrik PBF and boundary checksums are recorded in
[Maharashtra mapping](MAHARASHTRA_MAPPING.md).

Fifty charging identities were already active. The EV-only review identified
16 additional unambiguous charging locations and retained 11 nearby/overlapping
EV source records for review. It does not merge, delete, relink or reactivate
records. Existing/community/verified EV or unknown nearby identities still
block import. A separately mapped charger beside an explicitly OSM fuel-only,
unverified, ownerless site can be treated as a different amenity; EV-to-EV input
overlaps remain blocked. All 16 actual additions had no nearby live station or
input overlap, so that exception was not needed for production.

The importer supports `--ev-only`, combined with `--area maharashtra`, the saved
snapshot and the normal dry-run/local-apply safeguards. Named-area replay
remains append-only. Local replay after applying proposed **zero inserts and
66 unchanged identities**, retaining the 11 review cases. Generated snapshots,
SQL, per-row UUID/source manifests and reports remain ignored under `data/osm`
and `.local`.

The exact 16-row production append was rehearsed locally in a transaction and
rolled back. Production then used the shared station advisory lock (91309),
table locks, expected baseline fingerprints/counts, scope checks, OSM identity
guards and a fresh 100 m check against every live/inactive station. Existing
station/source rows were fingerprinted again after excluding the new UUIDs;
all existing rows and all product associations remained unchanged. No Auth,
reports, photos, RLS, bucket, environment, schema or paid resource was changed.

Production now has **1,490 active locations**, **66 mapped charging locations**,
1,491 total station rows including the existing inactive row, 1,484 OSM source
rows and 310 existing product associations. All new locations are unverified,
ownerless OSM records. Five charging locations in this snapshot have explicit
connector tags; the rest remain discoverable with a missing-details explanation.
This is OSM's available coverage, not a complete official register or live
operator directory. No new external data fetch was needed.

Station data: © OpenStreetMap contributors, [ODbL/source information](https://www.openstreetmap.org/copyright).
Tag semantics: [charging stations](https://wiki.openstreetmap.org/wiki/Tag:amenity%3Dcharging_station),
[connector tags](https://wiki.openstreetmap.org/wiki/Key:socket).

## Verification and release

**421 backend tests and 187 Flutter tests passed.** Flutter analysis reported
no errors or warnings (48 informational notices). New coverage checks generic
chargers with no product, connector counts/power/restrictions, source conflicts,
complete filtered map/group counts, stable overall totals, two-query nearby
reads, conservative import rules, EV request cancellation/cache keys, offline
metadata parsing, narrow/double-text panels and an EV station starting in-app
voice navigation. No Android device installation or physical charging/navigation
test has been performed.

The signed APK uses the existing production configuration and release key,
package `com.example.octane`, version **0.3.5+17**. It can update newly signed
v0.3.0–v0.3.4 installations without uninstalling. The original Phase15 APK uses
the unavailable original certificate.

### Live release verification

Feature commit `6fd2ca8a2413665340bfa260a5e129f0ce230541` was pushed to the
user's new repository and the existing `synkline/octane` Render source.
Render Free deploy `dep-dckma8hksfps73ep6hng` became live on 21 December 2026;
readiness passed and recent deployment error logs were empty. No new resources
or environment changes were needed.

Live HTTP checks returned 1,490 overall locations and 66 EV locations. Five
EV groups summed to 66, and the bounded detailed EV query returned all 66 pins.
Five had mapped connectors. Public station details matched the map metadata;
the Navi Mumbai-area nearby search returned 34 EV sites within 100 km. A route
to PowerGrid Charging Station returned 2,145.6 m, 199.8 s and five maneuvers.

Signed artifact: `Octane-Maharashtra-0.3.5-17.apk`, 95,449,786 bytes.
SHA-256: `804be28fee6bbb1e39a2890ebab91eb49fafa66d7a986ce7d9a9f229a068c6cd`.
Signature Scheme v2, the matching release certificate, package/version,
non-debuggable status, unchanged permissions and 16 KB ZIP alignment passed.
The APK contains the EV UI and existing native speech bridge; private signing
material remains outside Git and release assets.
