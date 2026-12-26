# Immediate community details and photos — v0.4.3

Open a fuel or EV station's popup or details page and select **Add fuel / charging
details + photo**. Sign in, choose an observed fuel product or charging connector,
attach a camera/gallery photo, and publish. Charging contributions can optionally
include labelled output power and connector count. The submission appears
immediately under **Community reported**, with its photo and timestamp. No
administrator approval or previously established station fuel catalogue is needed.

These are observations, not verified offerings, live stock, live charger status,
or vehicle-compatibility guarantees. They do not modify official/OSM/directory
catalogues, station verification badges, fuel availability views, EV filters or
trip compatibility matching. Established fuel availability reporting continues
to work separately. The legacy private suggestion API and previous pending
suggestions remain available for older APKs/admin review; the new app's station
pages replace that approval-dependent action with the immediate photo flow.

## Proximity, photos and free operation

The existing authenticated backend checks station scope/active status and GPS
distance, accepting the existing POSSIBLE/VERIFIED proximity envelope (150 m
effective distance by default), with accuracy above 0 and no worse than 35 m.
The client requests a fresh location when starting a submission. No remote admin
override exists for community publication. GPS proximity checks do not prove the
truth of a claim or provide device attestation.

A real, decodable photo is required for each contribution. Existing supported
JPEG/PNG/WebP validation, pixel limits, sanitization and metadata stripping apply.
Processed photos are limited to 2 MB and use the existing private storage bucket,
capacity accounting and read-only byte/thumbnail endpoints. Raw GPS coordinates,
account IDs and submission fingerprints are never returned in the public list.
GPS is checked but is not persisted on the new photo. Photo upload time is not
claimed to be the original capture time. Users are reminded that photos are public
and to avoid faces, number plates and personal documents.

Publication commits the image metadata and observation together after successful
storage. Invalid photos, failed uploads or exhausted storage publish nothing.
There is a limit of 10 photo contributions per account per rolling 24 hours.
The existing shared storage quota prevents this feature increasing the free plan.
There is no paid API, AI service, new server or subscription.

An account-scoped lock, submission UUID and fingerprint protect retry behavior.
A lost response can be retried from the open form with the same photo/payload
without duplicating storage. Editing details starts a new submission. A conflicting
UUID returns 409. Changing accounts disables the form. Pending new community
uploads are kept only while the form is open; this does not add a new durable
background upload queue. The existing availability-report photo queue is separate.

## Visibility and moderation

Public lists are paginated (mobile pages of 10, API maximum 50), newest first.
Reopen/refresh the station to load others' new observations. The public image
endpoint serves only visible contributions at active in-scope stations.
Administrators can hide or restore a contribution directly from the community
section using a required reason; this reuses the audited evidence moderation API.
Hiding the photo removes the whole contribution from public results, and retrying
the original request cannot republish it. Admins can still see hidden entries and
restore them. Corrections can be submitted as a new nearby photo observation;
moderation does not silently rewrite another user's original report.

## Schema and deployment

Alembic `20261223_11` adds only `community_station_details`, linking existing
users, stations, catalog fuel types and sanitized images. It has station/time and
user/time indexes, typed kind/count/power constraints and row-level security.
In production the table stays in the existing private `octane` schema. Only
`octane_runtime` receives SELECT/INSERT with matching backend policies; PUBLIC,
anon and authenticated client roles have no table grants. User authorization,
ownership, quotas and proximity are enforced by FastAPI. No direct client-table
API is introduced. Existing image moderation permissions remain unchanged.

The additive production table/permissions are created first while the old
version ledger remains `20261222_10`, preserving readiness during deployment.
The new service accepts both revisions. After deployment, advance the ledger to
`20261223_11`. No existing stations, fuels, photos or private suggestions are
reclassified or automatically approved. Prefer a forward repair over deleting
user observations or downgrading this migration.

Tests exercise immediate public access, missing offerings, charging attributes,
required sign-in/photo, out-of-range GPS, invalid fields, capacity failures, daily
limits, retry conflicts, catalogue/badge separation and admin hide/restore.
Flutter tests exercise the form, native-upload retry identity, account changes
and empty-catalogue stations. Complete suite totals and APK signature validation
are recorded in release notes. Physical-handset acceptance remains pending.
