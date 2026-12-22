# Fuel and EV points along a trip — Android v0.3.8+20

Navigation now shows **Coming up · Fuel & EV**, with the names and types of the
next mapped locations, their approximate distance ahead, and a full scrollable
list. The preview also shows these points before navigation starts. Users can
filter the list by All, Fuel or EV charging. A location supporting both appears
once and matches both filters.

Orange map points represent fuel stations, purple represents EV charging, and
teal represents both. Tapping a point or list item shows its name, operator,
address, distance ahead and offset from the route. Existing station details are
available through an explicit **Pause navigation & view station details** action.
This pauses guidance and preserves the original destination; it does not silently
add a stop or launch another navigator. Users return and resume when ready.

The lookup selects mapped public active locations within **1 km of the route**,
ordered by their closest mapped approach. It excludes the destination itself,
points before/after the line's endpoints, inactive stations, the withdrawn
directory IDs and points outside the configured Maharashtra service envelope.
Each physical station UUID appears once. Distances are estimates along the
route to that approach, not driving distance to the entrance. A nearby point
can need a detour, a different carriageway or a road entrance. The display makes
no live fuel-stock, charger-availability, queue, access or compatibility claim.
Existing station details retain their source restrictions and connector data.

The mobile navigation controller exposes monotonic route progress. Passed
points disappear and distances count down locally; GPS updates make no station
API or routing-provider requests. Normal reroutes carry a fresh point list with
the new route and reset progress. During recalculation the UI does not advertise
the old points as upcoming. An already-open station sheet resolves its position
against the new route or explains that it is no longer listed there. Paused or
unreliable progress is labelled as the last known route position. Arrival clears
the upcoming list.

## Backend and free-service behavior

The existing `POST /api/v1/stations/{id}/directions` response gains optional
`route_stations`, including availability, snapshot time, corridor, bounded items,
total count and truncation. Each item carries public station metadata, separate
fuel/EV flags, route fraction and perpendicular offset. Older clients ignore the
new field; the new client can still navigate if an older backend omits it or if
optional metadata is malformed. Unavailable lookups are not presented as an
empty/complete station list.

The existing free OSM/EV directory database, PostGIS and FOSSGIS/OSRM integration
are reused. There is no new API key, subscription, third-party station API,
schema migration, grant, cron worker or trip history. The existing runtime role
already has the required read and PostGIS permissions. Global routing rate
gating, upstream cooldowns and the private two-minute/8-entry road-route cache
remain unchanged. Point visibility is checked on every response, even when
the road geometry comes from that cache. The cached route object is not mutated.

PostGIS uses the geography index to narrow the 1 km corridor and measures the
route only once. A measured line uses the same cumulative spherical distances
as on-device progress. [ST_InterpolatePoint](https://postgis.net/docs/ST_InterpolatePoint.html)
projects each candidate to that line's measure, avoiding a fresh geographic
prefix-length scan for every station. Repeated visits to a station use one
closest approach, rather than multiple scheduled visits.

The optional lookup runs inside a savepoint with a two-second database timeout;
it restores the previous timeout and transaction on failure. Failed station
discovery does not discard an otherwise usable road route. Route coordinates
are bound parameters, never interpolated into SQL or logged by this service.
No current GPS samples or trips are persisted by this feature.

Responses contain at most **2,000 locations**. A larger result is explicitly
marked partial, with a prompt to refresh the route further along. The current
production dataset has 1,873 public locations, so that bound exceeds the entire
current dataset. Native map annotations show the **next 60 points**, refreshing
only when that set changes; the lazy list includes later loaded points. These
bounds keep network, rendering and database work manageable on free services.
Fuel/EV classification uses the existing EV evidence and explicit non-electric
offerings/OSM fuel tags for combined sites. An EV-directory listing alone is
not labelled a petrol station. All existing data licence credits are available
on the route screen and stop sheets/list.

## Validation and release

Backend tests cover corridor exclusion, order in both directions, fuel/EV/dual
classification, withdrawn/inactive sites, endpoints, truncation, cached-route
visibility refresh, zero-length trips, savepoint recovery, timeout restoration,
precise progress on bends and a 10,000-vertex route. Mobile tests cover names,
filters, map marker bounds/colours, GPS progression without requests, automatic
reroutes, invalid optional metadata, station-details destination preservation,
an open sheet during reroute, and 320 dp/double-text scrolling.

**453 backend tests and 208 Flutter tests passed.** Static analysis has no errors
or warnings; informational style/deprecation notices remain. Live checks and
signed APK verification are recorded after the release build. Native-map/GPS installation and road-navigation testing
on a physical Android phone remain pending. No held EV-directory candidates or
synthetic stations are imported into production by this change.
