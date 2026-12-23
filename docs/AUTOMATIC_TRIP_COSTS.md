# Automatic trip fuel and charging costs — v0.4.2

Select a saved vehicle, get a route, enter the current energy level and calculate
the stop plan. Price entry is no longer required. The planner shows an estimated
energy cost and a planning budget range, the initial reference rate with source
and date, and separate purchase estimates for each suggested stop. Expand
**Edit price (optional)** to override all unit rates; clear it and recalculate to
return to automatic selection. **Refresh reference rates** reloads the shared
backend cache; it does not force a new provider request for each user.

## Rate selection and sources

The bundled `mobile/assets/vehicles/energy_prices.json` and identical backend
`app/reference_data/energy_prices.json` contain 11 dated reference/assumption
entries. The six factual entries are numeric facts, not copies of source page
prose, branding or historical tables:

- **Petrol and diesel:** PPAC's IOC Mumbai metro reference, dated 22 December
  2026 in the initial snapshot (₹111.21/litre and ₹97.83/litre respectively).
  [Official PPAC bulletin](https://ppac.gov.in/download.php?file=importantnews/1797921547_PP_9_a_DailyPriceMSHSD_Metro_22.12.2026.pdf).
  The backend discovers the newest dated metro bulletin from the
  [PPAC homepage](https://ppac.gov.in/). It validates first-page table headings,
  both matching date columns and Mumbai's column position. This is a city
  reference, not an exact price for every outlet or premium fuel grade.
- **CNG:** [MNGL's official rate card](https://www.mngl.in/cng/rate-card): Pune,
  Nashik, Nanded and Sindhudurg, initially effective 12 November 2026. Numeric
  rates and the effective date are parsed from the public HTML rate card.
  The app uses a nearby reference only within 75 km. This proximity rule is a
  planning approximation, not a statement that an entire radius is served by MNGL.
- **EV:** matched stations' existing attributed directory snapshots, retained
  under the [existing directory licence notices](licenses/EV_DIRECTORY.md).
  Only complete INR/kWh numeric tariffs, numeric ranges or unconditional “Free”
  are parsed. Paid/unknown, per-minute/session, mixed AC/DC, conditional free,
  foreign-currency or additional-tax descriptions are not treated as complete
  unit prices. A site-level rate is not a verified connector-specific quote.
  The original source update date is preferred over the import snapshot date.

When no applicable fresh reference exists, the planner automatically uses these
**Octane planning assumptions**, reviewed 23 December 2026:

| Energy | Central rate | Planning range | Unit |
| --- | ---: | ---: | --- |
| Petrol | ₹110 | ₹95–130 | litre |
| Diesel | ₹100 | ₹85–120 | litre |
| CNG | ₹100 | ₹80–125 | kg |
| Auto LPG | ₹75 | ₹55–100 | litre |
| Public EV charging | ₹22 | ₹12–35 | kWh |

These are editable budgeting assumptions, not observed live prices or statistical
confidence intervals. Source links do not imply endorsement. For published area
references, the planning range is ±5% within 40 km and ±10% farther away. Mumbai
references can therefore support an explicitly labelled estimate elsewhere in
Maharashtra. Missing CNG coverage uses the generic assumption. Petrol/diesel
references older than seven days and CNG/site tariffs older than 90 days fall
back to assumptions. Source dates are displayed and never replaced by a refresh
timestamp. Actual prices can fall outside these ranges.

## Cost calculation

Fuel consumption equals estimated travel kilometres divided by the saved
vehicle's km/litre or km/kg. EV consumption uses km/kWh, multiplied by **1.10**
for a clearly stated charging-loss planning allowance. This is not telemetry or
a vehicle-specific measured charging curve.

**Trip energy cost** values the remaining journey, including energy already in
the tank/battery. Before the first stop it uses the initial area reference or
assumption. After a planned stop it uses that stop's applicable rate, until the
next stop. Access allowances from the existing planner are included, half before
and half after each stop. Low and high costs use the same segments with their
respective rate ranges.

**Planned top-ups** sum energy to add at each suggested stop times that stop's
rate. Filling/charging to the user's target may leave additional energy at the
destination, so this purchase total can differ from trip energy cost. When no
stop is required, purchases are zero while consumed energy still has a cost.
If mapped stop coverage is incomplete, the estimate does not imply that missing
fuel/charging access exists; both the coverage gap and incomplete purchase plan
remain visible. Progress and rerouting recompute costs for the remaining plan.

Tolls, parking, idle/session fees, unlisted taxes and premium-fuel surcharges are
excluded. Displayed charging prices may already include some taxes, but unknown
taxes are not silently added or claimed to be included. These are energy budgets,
not payment quotes or live availability guarantees.

## Free backend refresh, fallback and privacy

`GET /api/v1/energy/prices` is public and accepts no vehicle, route, account or
GPS data. It has a one-hour public cache header. On a due refresh it shares one
task across concurrent requests; it waits at most 20 seconds while the task can
finish in the background. Source checks are at most once per 24 hours per
process on success, or six hours after a partial/failed refresh. Each check makes
only three fixed-source requests: the PPAC homepage and selected PDF, plus MNGL's
rate-card page. There is no bulk historical import, API key, retry loop, provider
rotation, paid plan, external AI service or new server.

HTTPS verification remains enabled, redirects are not followed, and the selected
PDF must stay on the exact PPAC host/path with a valid dated filename. Responses
are bounded to 500 KB / 5 MB / 200 KB, source dates and numeric ranges are checked,
and older facts cannot replace newer ones. Changed source layouts or connection
failures retain the previous dated references. The cache is in memory, so free
service restarts reset its timers; the bundled snapshot remains the fallback.
`ENERGY_PRICE_REFRESH_ENABLED=false` disables third-party refresh without breaking
the endpoint or estimates. No database migration or production station-data
change is needed.

The mobile provider yields its bundled book first, then makes one shared backend
request when the planner is opened. A failure keeps the dated book. Closing the
planner releases this provider so a subsequent visit can fetch newer cached
rates. Manual price overrides remain in the existing ephemeral energy session.
Vehicle profiles continue to stay on the device. Search, reporting and GPS
validation rules are unchanged.

## Verification

Tests cover the price endpoint, concurrent cache refresh and failure backoff,
source date/column checks, hostile PDF links, ambiguous tariff rejection, real
directory tariff coverage, stale rates, geographic reference selection, zero-cost
charging, EV losses, segment weighting, consumed versus purchased energy, manual
overrides, anonymous request contents, offline fallback, and the actual planner
screen with no entered price. Release notes record complete suite counts and
production verification. Physical handset and driving acceptance remain pending.
