# Maharashtra mapping and stable map loading

## Implementation

`GET /api/v1/stations/map` accepts an ordered geographic bounding box, zoom,
selected fuel IDs and the hide-unavailable preference. It returns a stable,
unfiltered active coverage total separately from the number of matching stations
in the loaded area. Dense areas and wide zooms use aligned server grid groups.
At most 200 individual station details or 81 grid groups/singletons are sent;
group counts plus singleton counts represent the complete matching window.
Existing Nearby radius searches remain bounded at 100 km with `has_more`.

The PostGIS geography index supplies a window prefilter followed by exact latitude
and longitude checks. Counts share one database round trip. Products are fetched
in one batch only for individual pins, not every station in the state. No paid
map API, new runtime dependency or larger cloud instance is required.

The Flutter map retains pins and the last known coverage total during refreshes.
Loading and failed-update states are explicit. Request generations/cancellation
discard late responses; only completed windows at matching zoom/filter settings
are reused. Failed windows can retry. GPS-permission denial no longer schedules
another map request after each data update. SQLite caching runs after successful
map reads without blocking display. Offline data remains explicitly partial;
the 500-station disk cache does not claim to contain Maharashtra offline.

The statewide overview is a browsing camera only. GPS verification thresholds,
report freshness, authentication, ownership, moderation and photo rules remain
unchanged. The service envelope is 15.60–22.10 N, 72.60–80.95 E, including border
fringes. It is not an authoritative administrative boundary.

## Source and import

The OSM administrative area query selects `ISO3166-2=IN-MH`, admin level 4.
Shared Overpass requests returned server/non-JSON errors, so the import uses a
checksum-verified, dated Geofabrik Western Zone PBF instead. The extraction tool
keeps fuel/charging features and the Maharashtra state boundary, then checks
each node or way/relation bounding-box centre against that boundary. Stable
OSM type/ID, version, timestamp and selected tags are retained. No Google
listings, registration claims, live stock or verification are invented.

`python -m scripts.import_osm_extract --help` documents offline conversion.
It needs `osmium-tool` only on the operator's preprocessing machine/container.
The application's normal dependencies remain unchanged. Generated snapshots,
raw PBFs, sensitive review artifacts and backups stay ignored under `data/osm`
or `.local`. Keep source checksums and review manifests for reproducibility.

The importer uses a conservative spatial grid before exact 100 m duplicate
checks instead of issuing an all-pairs database query for every station pair.
Existing type/ID matches stay unchanged in named-area expansion imports.
Potential duplicate mappings are skipped for review; no proximity merge or
deletion occurs. Production inserts must recheck against every live station,
including inactive records, under the shared station lock, and retain manifests.

Station data: © OpenStreetMap contributors,
[ODbL/source information](https://www.openstreetmap.org/copyright).
Dataset coverage may be incomplete or outdated. Public redistribution of derived
station data must retain attribution and meet applicable ODbL obligations.

## Validation and mobile release

- 387 backend tests passed on isolated PostGIS, including dense statewide windows,
  exact representation counts, filtering, geometric limits and bounded payloads.
- 152 Flutter tests passed, including map race/cancellation/failure/retry checks.
- Flutter analysis passed with no errors/warnings; the installed 3.50 prerelease
  SDK reports informational Material deprecations.
- No new schema migration is required. A new APK is needed for the map UI changes.
  The current release signing key was not found at either documented local
  location; a matching-key release build remains dependent on the owner supplying
  its local signing configuration. Never uninstall the existing app to work
  around a signing mismatch, as doing so can erase pending contributions/photos.

Production rollout and statewide import results will be recorded after verification.
