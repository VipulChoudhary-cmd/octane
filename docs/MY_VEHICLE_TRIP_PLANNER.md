# My Vehicle and fuel / charging trip planner

Android v0.4.0 (version code 22) adds an offline India vehicle catalogue and
account-separated local vehicle profiles. Open **My Vehicle** from the map's
car button or Profile → Application. Choose vehicle type, company, model and
engine / battery variant; specifications do not need to be typed. Save up to
20 vehicles, edit/remove them, and choose a default.

## Catalogue and estimates

The original factual selection in `mobile/assets/vehicles/india.json` contains
25 companies, 129 model families and 275 powertrain selections. It covers cars,
SUVs, motorcycles and scooters, with selected petrol, diesel, factory CNG,
petrol hybrid and battery-electric variants. Popular Swift and Amaze trim
selections supplement the engine / transmission and battery-family choices.
It is not an exhaustive trim list or a compatibility database for every year.
Users must choose the matching engine / battery generation. Brand product and
brochure sources are retained for each entry and can be opened in the app.
No manufacturer photos, logos, brochure prose or paid database is bundled.
Maintain the original selection with `python mobile/tool/build_vehicle_catalogue.py`;
this uses only Python's standard library and makes no external requests.

**Range and efficiency are explicitly editable Octane starting assumptions,
not manufacturer-certified mileage, battery usable capacity or promised range.**
Default car assumptions are 15 km/litre petrol, 17 km/litre diesel, 22 km/kg CNG
and 5 km/kWh electric. Two-wheeler assumptions are 40 km/litre petrol,
65 km/kg CNG and 25 km/kWh electric. Battery-labelled variants start with
nominal kWh × the segment's efficiency; other full-range estimates are segment
assumptions. Users can adjust both values to their experience. Neither fuel
grade, ethanol suitability nor premium-fuel savings is inferred from a name.
Check the matching owner's handbook for fuel grade and model-year requirements.
CNG planning does not silently add the petrol backup tank to its range.

The vehicle catalogue itself is available offline. Profile persistence acknowledges
the storage write before reporting success. Invalid existing data produces a
recoverable error without overwriting it. Guest and account stores are separate;
logout/account changes invalidate in-memory vehicle selections and trip-energy
sessions. Profiles are not uploaded or synced between devices. Clearing app
storage or uninstalling removes them. No registration number is collected.

## Planning a trip

Choose **Plan a fuel / charging trip**, pin a destination on the map (city chips
are starting points, not an address search), then load a route from current GPS.
The destination must be within the existing Maharashtra coverage envelope.
Existing station directions also contain the vehicle planner.

Enter the current fuel/battery percentage, reserve margin (5–40%) and target
level after stops (50–100%; EV default 80%). An optional entered price calculates
an energy budget; no live station prices are invented. Results show remaining
range, estimated arrival reserve, suggested stops, an alternative where mapped,
energy consumption and optional energy cost. The planner seeks the furthest
mapped matching stop reachable above the reserve, and repeats for up to 20 stops.
A missing link produces an explicit incomplete plan and coverage-gap distance.
There is no guarantee that every Maharashtra station is in the dataset.

Fuel matching uses individual product codes and explicit OSM fuel tags, never
the generic `CONVENTIONAL` / `GAS` category, a brand name or a generic fuel pin.
EV matching uses explicitly mapped connector codes. MG Comet is not treated as
CCS2-capable. Proprietary electric scooter charging is not equated with CCS2,
Type 2, generic household outlets, or the similarly named Type 6 standard.
Stations without adequate product/connector data remain visible in the existing
along-trip list, but do not fill a compatible-stop gap.

Distances ahead use the existing measured route fraction. An access allowance
of 5 km plus twice each stop's mapped lateral offset is included in range and
budget calculations; half is consumed approaching the stop and half after
topping up to rejoin the route. **This is not a measured road detour.** Users
can request an actual road route to a suggested/alternative station. This pauses
navigation to the original destination, opens ordinary in-app navigation to the
stop, and preserves the original destination for manual resumption. It does not
silently change destinations or start two GPS/voice sessions. Update fuel/battery
level after the stop. Stations are not automatically added as waypoints.

Estimated range decreases with observed navigation progress once per movement;
rerouting preserves the estimate instead of resetting the tank/charge. A
navigation pause or station visit requires a current-level update. No fuel sensor,
OBD, live battery connection, traffic, weather, elevation or charging curve is
used. Charging time, live occupancy, opening hours and fuel stock are not
promised. Two-wheeler users must check restrictions: the existing free router
uses a car-driving profile and may include car-only roads.

## Backend and free operation

`POST /api/v1/directions/trip` accepts only an ephemeral UUID, origin and
destination coordinates. It reuses the existing OSRM provider, PostgreSQL global
request gate, short bounded memory cache, cooldowns and private/no-store response.
It writes no station, vehicle, route history or database schema. Public route
station discovery adds bounded product/connector fields in its existing query;
old clients ignore them, and the new client treats their absence as unknown.
Vehicle details and fuel/battery levels stay on the device. Coordinates go to
the existing backend and routing provider only when directions are requested.

No Google billing, AI provider, paid catalogue, new server, paid routing service
or booking service is enabled. Free shared routing and the existing free Render
service retain their usage/availability limits. Navigating a chosen stop requests
a route on demand; the app does not fan out routing calls for every candidate.

## Verification

The full Flutter suite passed 230 tests; the expanded vehicle-focused suite
passed 19 tests, including three additional account-switch, EV and repository
regressions. All 462 backend tests passed against an isolated PostGIS test
database with synthetic authentication settings. Static analysis has no errors
or warnings; the SDK reports informational deprecations and style notices.
Tests cover catalogue bounds and uniqueness, persistence and
account separation, cascading selection without manual specifications, energy
conservation, reserve/connector/product matching, access allowances, missing
coverage, navigation progress and generic endpoint privacy/validation. Physical
handset, vehicle range and driving acceptance still require real-world testing.
