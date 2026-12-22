# Crowd reports and favourite stations — Android v0.3.7+19

Users can report **Low / Moderate / Busy** at a fuel or EV station from its map
popup or details page. The newest valid community observation is displayed with
its age and the number of distinct reporting accounts in the last hour.
The label expires exactly **one hour** after server receipt. With no current
observation, the app shows **No recent crowd reports**. This is not a live queue,
waiting-time prediction or consensus estimate. Existing fuel-availability
freshness windows are independent and unchanged.

Submissions require the existing authenticated account and nearby GPS policy
(accuracy at most 35 m, effective distance at most 150 m). GPS coordinates are
used to check proximity and are not persisted in the crowd table. Reporter
identities, submission keys and locations are absent from public crowd responses.
Inactive, out-of-scope and withdrawn stations cannot receive or expose reports.
There is no remote administrative GPS bypass for crowd reports.

`GET/POST /api/v1/stations/{id}/crowd` provide the read/write API. The latest
submission key replays safely; using it for another level gives 409. Account
advisory locks serialize concurrent submissions across workers. A 30-second
account throttle and five-minute per-station update interval prevent accidental
repeats. Responses are not HTTP-cached. The client retains the same key after
an uncertain outcome, disables duplicate taps and checks sign-in changes after
GPS acquisition. Reads refresh once per minute while the panel is visible;
the displayed label also expires locally, using elapsed time from server time.
Polling stops in the background and does no work on inactive routes.

Migration `20261221_09` adds `crowd_reports` with one row per account/station,
level checks and indexes for recent station/account observations. New reports
replace that account's previous observation at that station. Expiry is a read
filter, not a cron task or growing event log. Production uses private schema
`octane`, RLS enabled and no direct `anon`/`authenticated` table access. All
writes go through backend authentication. No role, Auth or Storage policy changes
are needed. Apply the additive DDL while the ledger remains at 08, deploy the
new backend, then advance the existing Alembic ledger to 09. Readiness accepts
08 and 09 during the rollout. Local development and isolated test DBs also
use the Alembic migration.

The existing favourites feature is now prominent: **heart buttons** appear in
Nearby cards, map popups and details, and the bottom navigation has a dedicated
**Favourites** tab. Existing `stars.<account>` lists are preserved. Saved station
IDs and names stay on the device, separated by signed-in account or guest;
there is no cross-device sync. Guest users can save favourites. Failed ID-list
writes roll back the visible change, writes are serialized and a saved name is
shown when a connection fails. A maximum of 500 favourites bounds local storage.
Withdrawn directory IDs remain hidden. Lazy loading uses full-height placeholders
to avoid starting hundreds of detail requests at once. Existing directions and
station-cache behavior are retained.

Station creation already had a Maharashtra-wide backend envelope; old Navi Mumbai
development wording remained in the form and error. The client now says
Maharashtra, and development defaults, `.env.example`, `render.yaml` and live
catalog policy use south 15.60, north 22.10, west 72.60, east 80.95. This is a
service envelope, not an authoritative administrative polygon. Nagpur, Pune and
Ratnagiri are covered; the API regression also creates a synthetic Nagpur station
in the isolated test database. No synthetic station is added to production.

The existing free Render/Supabase services, OSM maps and free routing are reused.
No API key, subscription, cron worker or paid resource is introduced. Production
station coverage remains 1,873 public active locations, including 450 EV locations.
The previously held EV directory candidates remain unimported.

## Validation

443 backend tests and 198 Flutter tests passed. Tests cover exact one-hour expiry,
future-date exclusion, latest-person selection, public privacy, GPS/auth guards,
concurrent rate limiting, bounded replacement, hidden stations, Maharashtra
contributions, saved-list persistence/restart, account isolation, withdrawn IDs,
offline saved names, retry keys, account changes during GPS and 320 dp/double-text
accessibility. Final static analysis has no errors or warnings; informational
deprecation/style notices remain.

Production DDL was verified with RLS enabled and no direct client read/write
privileges. Project checks show no new issues; the pre-existing
[leaked-password-protection warning](https://supabase.com/docs/guides/auth/password-security#password-strength-and-leaked-password-protection)
is outside this change and was left unchanged.

APK signature, certificate compatibility, version, permissions, alignment and
live deployment checks are recorded after release. Physical-device installation,
GPS attendance and road-navigation acceptance remain pending.
