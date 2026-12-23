# Location suggestions and three place actions — Android v0.4.1

The location search bar is available on Map, Nearby and the vehicle trip
destination screen. Type a city, locality, address or landmark, select a
suggestion, then choose one of three actions:

1. **View on map** opens the map at the selected point, draws a blue place marker,
   and loads stations/groups for that view. Existing station filters remain in
   effect. The place banner can be cleared; the GPS button recentres normally.
2. **Find nearby stations** opens Nearby centred on that place, initially showing
   both fuel and EV stations. Station filters/radius then work around the selected
   centre. Distances and the centre label explicitly refer to the searched place.
   Refresh retains that centre; the GPS/recentre button switches back only after
   obtaining a real location fix. Previous station-name/fuel restrictions are
   cleared when starting a new location-centred search.
3. **Plan a trip here** uses the selected point as an ephemeral destination and
   opens existing directions and the vehicle fuel/charging planner. Its starting
   point comes from fresh GPS, never from the searched place. Existing foreground
   voice navigation, rerouting, stations along the route and My Vehicle are reused.

Search suggestions are currently scoped to Maharashtra. A search result is a
mapped geographic point, not proof of a business, station or exact entrance.
No station inventory, crowd report or verification record is created by searching.

## Free sources

The bundled **23,239-place Maharashtra index** comes from GeoNames' public India
export under **CC BY 4.0**. Populated places, districts and selected railway,
airport, hospital, university, market and other landmark feature types are kept;
historical/abandoned populated-place codes are excluded. The state is selected
using the administrative codes export, not only the coverage rectangle.
Names, a bounded list of aliases, district, coordinates, kind and population rank
are retained. This is a filtered snapshot, not a complete address catalogue.

The compact mobile file is `mobile/assets/places/maharashtra.json`; a gzip copy
is bundled with the backend. Source SHA-256 values, date, licence, attribution and
modification notice are inside the snapshot. Rebuild with:

```powershell
python mobile/tool/build_place_index.py --input-dir .local/place-search
```

That directory must contain the downloaded `IN.zip`, `admin1CodesASCII.txt` and
`admin2Codes.txt`; the build script makes no network request. Download originals
from [GeoNames' export directory](https://download.geonames.org/export/dump/).
See the [format and CC BY 4.0 notice](https://download.geonames.org/export/dump/readme.txt),
[GeoNames](https://www.geonames.org/about.html), and
[CC BY 4.0](https://creativecommons.org/licenses/by/4.0/).

An independent **199,895-record OpenStreetMap index** adds named streets,
landmarks and mapped addresses from the existing Geofabrik Western Zone snapshot
dated **19 December 2026**. The complete Maharashtra administrative polygon filters
the regional data, including Vidarbha. Ways use representative points or street
midpoints, not assumed entrances. Adjacent map objects can have the same name;
very close same-kind duplicates are omitted. Railway aliases support queries such
as “Pune railway station”. Labels prefixed “near” are approximate town context,
not verified municipal addresses. Missing or unnamed addresses cannot be found.

OSM is stored separately under **ODbL 1.0**, retaining attribution, source hashes,
changes and stable OSM IDs in `mobile/assets/places/maharashtra_osm.json`. This
publicly distributed modified database is available in both repositories. Its
backend gzip copy is `backend/app/reference_data/maharashtra_osm_places.json.gz`.
It is not relicensed as CC BY 4.0. GeoNames remains an independent source.

Rebuild the OSM index with Shapely and `mobile/tool/build_osm_place_index.py`.
First use `osmium tags-filter western-zone.osm.pbf nwr/name nwr/name:en
nwr/addr:street -o search-named.pbf`, then `osmium export search-named.pbf -a
type,id -o search-named.geojson`. Pass `--input search-named.geojson --boundary
maharashtra-boundary-full.geojson --pbf western-zone.osm.pbf` to the builder.
The full state relation is OSM **1950884**. No runtime data download is required.

All **223,134 source records** are bundled, asynchronously parsed, and searched
on the device. Up to eight suggestions are ranked by exact name, prefix and
source rank; aliases and city/street context also match. Suggestions do not use
crowd reports, a paid service, API keys or a geocoder network request. Clearing or
editing search rejects stale asynchronous results. Maps, station discovery and
directions retain their existing network requirements and free usage limits.

Production checks found that Photon was unreachable from Render although direct
local requests succeeded. A [reported Render restriction](https://github.com/komoot/photon/issues/1152)
confirms that the shared service cannot be relied on for this deployment. The
released app therefore uses offline suggestions exclusively. It does not rotate
endpoints, bypass restrictions, or use public Nominatim autocomplete.

The optional backend Photon adapter remains **disabled by default** with
`PLACE_SEARCH_ENABLED=false`. The mobile screen does not call it. A future
operator-controlled compatible instance can be configured with
`PLACE_SEARCH_PHOTON_URL`; enabling one requires its own capacity/policy review.
The adapter retains strict Maharashtra response validation, a 512 KiB bound,
eight-second timeout, a shared 1.1-second advisory gate, one-hour caches and
best-effort budgets of 30 requests/hour and 120/day. The existing anonymous
`POST /api/v1/places/search` returns bundled offline results while disabled.
No new server, paid plan, environment secret or database migration is needed.

The search screen credits both sources and links their licences, including
[GeoNames CC BY](https://www.geonames.org/about.html), the
[Geofabrik extract](https://download.geofabrik.de/asia/india/western-zone.html), and
[OpenStreetMap ODbL and attribution](https://www.openstreetmap.org/copyright).

## Privacy and location correctness

Typing and selecting suggestions sends no query to a geocoder and stores no
durable search history. Selecting an action sends the selected coordinates to
the existing map, station or route service as needed.

The optional `POST /api/v1/places/search` accepts only bounded query text and
returns `Cache-Control: private, no-store`. Query text is in the request body,
not the application's access-log URL. The app sends no user ID, authentication
data or device GPS to the geocoder. It stores no durable search history. Bounded
in-memory caches on the client/backend avoid repeated public requests. No query
or upstream-response logging is added; HTTPX informational URL logging is disabled.

The map camera target, Nearby search centre and actual `GpsReading` remain
separate. Search never grants physical-presence, contribution or reporting rights.
Map browsing preserves any genuine fix; Nearby can search another city without
asking GPS and without replacing the genuine fix. Directions still require the
normal fresh-location checks.

## Validation

The full Flutter and backend suites passed; backend checks used isolated
PostGIS and synthetic authentication. Static analysis has no errors or warnings
(existing SDK informational notices remain). Signed APK and live deployment
verification are recorded with the release. Tests exercise the real selection sheet and all three
actions, destination registration with actual-GPS origin, stale-result cancellation,
offline aliases, cache/budget behavior, provider parsing/region filters, the shared
gate, Nearby centre retention/recentring and GPS separation. Physical handset,
keyboard and map-gesture acceptance still require device testing.
