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

Common-place suggestions and aliases work offline, after asynchronous loading
and parsing of the bundled index. The index does not use local crowd reports.

**Photon / OpenStreetMap** supplies online address/landmark enrichment. The
[public Photon policy](https://github.com/komoot/photon#demo-server) permits
very occasional searches and provides no availability guarantee. The client
answers ordinary local matches offline. Unmatched text and address/landmark
qualifiers use a 900 ms debounce; an explicit online-search button is also
available. At least three characters are required online. Requests are spaced
at least four seconds apart per repository instance, with no automatic retry.
Clearing/editing/back navigation cancels pending work and rejects late responses.

The backend uses one fixed, configurable HTTPS Photon endpoint, identifies Octane,
requests India plus the coverage rectangle, and rejects responses outside
Maharashtra or with invalid coordinates. Exact named railway stations rank ahead
of similarly named bus facilities. Up to eight results are shown. Photon results
are bounded to 512 KiB and an eight-second upstream timeout.

A separate PostgreSQL advisory transaction gate spaces upstream dispatches by
at least 1.1 seconds across overlapping instances. Per-process best-effort budgets
of **30 dispatches/hour and 120/day**, bounded one-hour memory caches and provider
cooldowns keep shared-server use occasional. Budget/cache state is not durable
across restart; the database gate still coordinates dispatches. No migration or
new database permission is required. Busy/unavailable/limited search preserves
offline suggestions and displays a clear message. The app never rotates public
endpoints, performs bulk geocoding or uses the public Nominatim autocomplete API.

`PLACE_SEARCH_ENABLED=false` disables online lookup. `PLACE_SEARCH_PHOTON_URL`
can point to a compatible Photon endpoint without an APK update. The default
remains `https://photon.komoot.io/api/`; no paid host or API key is provisioned.
Existing free Render, database, maps and routing plans are retained.

Search results credit GeoNames or OpenStreetMap / Photon, with source/licence
links and privacy details in the search screen. OSM data remains subject to
[ODbL and attribution](https://www.openstreetmap.org/copyright).

## Privacy and location correctness

`POST /api/v1/places/search` accepts only bounded query text, anonymously, and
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

All 248 Flutter tests and 477 backend tests passed; backend checks used isolated
PostGIS and synthetic authentication. Static analysis has no errors or warnings
(existing SDK informational notices remain). Signed APK and live deployment
verification are recorded with the release. Tests exercise the real selection sheet and all three
actions, destination registration with actual-GPS origin, stale-result cancellation,
offline aliases, cache/budget behavior, provider parsing/region filters, the shared
gate, Nearby centre retention/recentring and GPS separation. Physical handset,
keyboard and map-gesture acceptance still require device testing.
