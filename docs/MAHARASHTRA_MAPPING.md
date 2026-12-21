# Maharashtra mapping and stable map loading

## Implementation

`GET /api/v1/stations/map` accepts an ordered geographic bounding box, zoom,
selected fuel IDs and the hide-unavailable preference. It returns a stable,
unfiltered active coverage total separately from the number of matching stations
in the loaded area. Dense areas and wide zooms use aligned server grid groups.
At most 200 individual station details or 81 grid groups are sent;
group counts represent the complete matching window, including one-station cells.
Existing Nearby radius searches remain bounded at 100 km with `has_more`.

The PostGIS geography index supplies a window prefilter followed by exact latitude
and longitude checks. Counts share one database round trip; overviews use two
round trips in total, including grouped coordinates. Products are fetched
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
checksum-verified, dated Geofabrik Western Zone PBF instead. Its state relation
has incomplete member data, so the complete relation 1950884 was obtained from
the official OSM API and exported as GeoJSON. The extraction tool
keeps fuel/charging features and checks
each node or way/relation bounding-box centre against that boundary. Stable
OSM type/ID, version, timestamp and selected tags are retained. No Google
listings, registration claims, live stock or verification are invented.

`python -m scripts.import_osm_extract --help` documents offline conversion,
including `--boundary` for a separately completed OSM state-boundary export.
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

- 390 backend tests passed on isolated PostGIS, including dense statewide windows,
  exact representation counts, filtering, geometric limits and bounded payloads.
- 152 Flutter tests passed, including map race/cancellation/failure/retry checks.
- Flutter analysis passed with no errors/warnings; the installed 3.50 prerelease
  SDK reports informational Material deprecations.
- No new schema migration is required. A new APK is needed for the map UI changes.
  The current release signing key was not found at either documented local
  location; a matching-key release build remains dependent on the owner supplying
  its local signing configuration. A debug APK (0.3.0+12) was built successfully
  after updating AGP from 9.1.0 to the SDK-required 9.1.1 patch. Its certificate
  differs from the recorded production certificate. Never uninstall the existing app to work
  around a signing mismatch, as doing so can erase pending contributions/photos.

## Verified production rollout

The owner authorized the existing `My Workspace` Render target. Repository write
access was initially unavailable; after the owner granted/accepted access, the
tested source commit `9dfb002062d755efb05ff58066067118dcbedf9e` was pushed and
deployed as `dep-dcjv82rncjis73bahsh0` (live at 15:28:46 UTC on 20 December).
The four existing service scope overrides now use the Maharashtra envelope.
No other environment keys, secrets, roles, services or paid plans were changed.

The source `western-zone-261219.osm.pbf` is 225,572,633 bytes. Its published MD5
matched, and SHA-256 is
`b786e5f81a87aa7f45e67670b793b91b37f4e7fd600d54b078320116a2c61994`.
The derived Maharashtra snapshot SHA-256 is
`90daa72630d112e33aa4a24aa79fd5711a5ef1e61d67dcda5fea72b5e30f107f`.
It contains **1,739 unique OSM features: 1,662 fuel stations and 77 charging
locations**. This is available OSM coverage, not every registered physical station.

| Result | Count |
|---|---:|
| New unverified locations added | 1,423 |
| Already-imported source identities retained | 45 |
| Ambiguous/overlapping source records skipped for review | 271 |
| New explicitly mapped product associations | 270 |
| Active production locations after import | 1,474 |
| Total production locations, including one pre-existing inactive record | 1,475 |
| Source identity rows after import | 1,468 |

Production started with 52 station rows (51 active), 45 sources and 37 offerings.
It now has 307 offerings and occupies about **21 MB**. All 1,423 additions are
OSM-sourced, active, unverified and ownerless, with no reports or image records.
No current stock was manufactured. The 271 input-overlap records remain in the
review artifact; they can include duplicate mapping and distinct adjacent pumps.
No automatic merge, deletion or claim of official registration was made.

Before applying, affected tables were backed up in 13 DPAPI-encrypted fragments
under `.local/maharashtra-production-backup`, with verified decryption round
trips and SHA-256 checksums. This targeted snapshot covers station, source and
offering rows, view definition/revision, previous scope and fingerprints of the
other nine application tables; it is not a full Auth/photo-object backup.
The affected rows were restored to isolated local `octane_mh_rehearsal_test`
and the eight exact guarded batches were rehearsed. Production batches then
rechecked 100 m proximity, external identities and the expected candidate set
under advisory lock 91309 and table locks before appending rows. All original
station/source/offering rows remained unchanged; fingerprints of users, fuels,
reports/items, photos, receipts, suggestions, moderation audit and confirmations
matched after commit. Per-batch UUID/source manifests are retained locally.

Read-only production replay found **1,468 unchanged identities and zero inserts**
among the unambiguous inputs. Local replay also proposes no writes, retaining the
271 review cases. Local development has 1,472 locations because its baseline has
four development seeds rather than production's seven community records.

Public HTTP checks returned the same **1,474** statewide count three times and
verified all group/pin counts add up to the full queried window without
truncation. The first deployed implementation returned one pin and eight groups
in a 1,353-byte response; the overview follow-up groups singleton cells too,
avoiding two extra database round trips. Twelve city windows, representative
station details, and every original public station ID passed live checks.
These are query windows, not official municipality counts or device benchmarks.
Observed HTTP requests still take roughly 1–3 seconds over this network; the
client retains pins during that wait. Render Free can still cold-start after idle.

The new backend and statewide dataset are live. The installed old APK does not
gain the new count/loading UI without a mobile update. The built debug APK is
`mobile/build/app/outputs/flutter-apk/app-debug.apk`, 200,780,771 bytes, SHA-256
`28d0e4a3d32ce51e03c645a2775a633f80fe7be34b231605509b1893899353ad`.
Its debug certificate SHA-256 is
`23cd1e5ac7580d8b4341743bc72431a7ca40cbf8ae74502974597ebdc1482411`.
It must not be presented as a matching-key update to the existing release app.
An owner-supplied local release signing configuration remains necessary; no
device installation, account change or removal of existing app data was performed.

The owner supplied `D:\Octane-Production-Phase15.apk.zip` for comparison. It is
the APK itself with an additional `.zip` suffix, not an archive containing a
keystore. Android signature verification passes, package `com.example.octane`,
version `0.2.0` / code `11`. Its SHA-256 is
`d72a4028c9efb1f891b303711c4e7d8c74b5b4134a56a0ff1a1e6080b59f1d71`, and its
release certificate SHA-256 is
`36ddc1364e51ce11bb50aeb3247b1a9205c41c1a9e54d0d1605ba7cfc97353da`.
It contains no `.p12`, `.pfx`, `.jks`, `.keystore` or `key.properties` entries.
The local Android debug key does not match this certificate.

An optimized release build using the production configuration completed with
the explicit `OCTANE_UNSIGNED_RELEASE_EXPORT=1` handoff option. Normal release
builds still require signing credentials. The unsigned `0.3.0` / code `12` APK
is 94,911,322 bytes, SHA-256
`300ae701b6949782995c115808dbf04efbb374a68ff0cb34a8da9bb27edd61b2`.
Package/version checks and 16 KB ZIP alignment verification passed; it is not
debuggable and signature verification fails as expected for an unsigned file.
The clearly named artifact and signing instructions are in the ignored local
`.local/release-handoff` directory. This artifact must be signed by the original
release key holder before installation; it is not an installable production
update yet.

The owner subsequently authorized a new signing identity because the original
key is unavailable. The replacement installable release is now
`.local/release-handoff/Octane-Maharashtra-0.3.0-12.apk` (94,953,149 bytes), SHA-256
`7a597b53ae64eb59c25ea892aec1cd698ba14c0633a0eb7b3319054deed206f5`.
Android v2/v3 signature verification and 16 KB ZIP alignment checks pass; package,
version, and non-debuggable status match the unsigned build. Its new certificate
SHA-256 is
`49c0752b2fe2853e7ddcf5311d512c87aad1be4545468333b18eb9ac3ec888ab`.

The new RSA-3072 PKCS12 identity (alias `octane`) is saved under
`D:\Octane_Signing\Octane-20261220`, with an exact verified backup under
`D:\Octane_Backups\signing\Octane-20261220`. Each contains the encrypted keystore,
its privately saved random password and public certificate. Access to the private
directories/files is restricted to the current Windows user and LocalSystem.
The ignored `mobile/android/key.properties` now configures normal future release
builds to use this identity; no private material is committed. Both copies are
on the same drive, so the owner should preserve the complete backup off-computer.

This new signature cannot update the original Phase15 installation. Users must
uninstall the old app before installing this replacement, which removes local
app data and sign-in sessions. This does not delete backend accounts or persisted
server data. Subsequent higher-version releases signed with this new identity
can update the replacement installation normally. No device installation or
uninstallation has been performed; device behavior remains untested.
