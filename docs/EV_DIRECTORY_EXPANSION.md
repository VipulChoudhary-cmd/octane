# EV directory expansion — Android v0.3.6+18

This release expands beyond the initial 66 OSM charging locations using two free
published snapshots. It retains the EV filter, bounded map groups, stable totals,
offline public cache, in-app routes and foreground voice navigation/rerouting.
Booking remains deferred. No runtime directory API, API key or paid service is
introduced.

## Sources and reuse

- **EV Charge India / Reclaim Chennai:** 1 December 2026, commit
  `728d206505574b3ebef678327315ca52543393ca`, published under ODbL 1.0.
  The snapshot contains 4,034 Maharashtra entries, 2,388 with connector records.
  The publisher aggregates multiple named operator/community directories;
  these are directory listings, not Octane operator integrations or live status.
  [Dataset, licence and source notices](https://github.com/reclaimchennai/india-ev-charging-dataset).
- **Open Charge Map official export:** commit
  `8e3bedca48ca94807d96b2f5e7ee02cffe63ae54`, 22 April 2026.
  Only published contributor records (provider 1, CC BY 4.0) are selected.
  Nonoperational, planned, removed and unpublished records are rejected; other
  providers with different licence terms are excluded.
  [Official export](https://github.com/openchargemap/ocm-export),
  [OCM terms](https://openchargemap.org/about/terms).
- Existing **OpenStreetMap** data and attribution remain intact.

The raw Reclaim India JSON SHA-256 is
`05d3ea013d14872ec678de40204b8beea25f32ea1ce7424d0f1b445c0a65d5fa`.
OCM reference JSON SHA-256 is
`39c5a5a51a06c9370aa58f6574c335e8e6496bf8e159ada63717e26e13c4f045`.
The complete Maharashtra boundary SHA-256 is
`bccf2a1eba644cbb0abf08940ae3bcf5c041e65de5dda38186e83661b52131cc`.

Public ingestion excludes explicit private, staff/customer-only and membership
restrictions, and unrecognised access-code combinations. Conflicting restricted
venues within 50 m are held out even when another directory calls them public.
The final candidate filter rejects private/residential names, staff quarters,
hostels, police/military and institutional/corporate venues, including 913
merged-directory venue records, 44 restricted access records, 28 OCM access
records and 12 OCM venue records. Fifteen nearby conflicting venues are held out.
Missing access information is not advertised as unrestricted access.

Automatic approval review rejected further production batches after finding
restricted venues and then required independent verification of the remaining
large payload. No rejected batch was executed through another channel.
The release therefore contains only the accepted early imports that survive
the stricter exclusions: **383 new public locations**, plus **16 enriched existing
sites**. Production has **450 EV locations and 1,873 public active locations**.
The **2,478 remaining candidates are not imported**; a local CSV is prepared for
review. This is partial directory expansion, not exhaustive Maharashtra coverage.

The database tool declined cleanup deletion. Consequently **117 withdrawn early
rows are retained internally** and excluded from map/nearby counts, details,
directions and duplicate endpoints. Their UUIDs are in `excluded_ev_ids.json`;
the release dataset omits them and the new APK excludes old cached copies.
No user content or original station is deleted. Raw active database totals
(1,990) intentionally differ from public totals (1,873).

## Reconciliation and provenance

`python -m scripts.import_ev_directories --help` describes the offline planner.
It validates numeric coordinates and checks the complete Maharashtra state
polygon, including Vidarbha. It rejects test/unnamed/planned records, preserves
stable source keys, uses a spatial grid, and conservatively reconciles names,
operators and distances against the existing station baseline and the input.
Inactive or ambiguous nearby EV/unknown records remain for review. Proximity
alone does not establish an operator match or authorise overwriting a site.

The full filtered candidate plan contains 2,861 potential new locations and
16 matched existing sites, with 52 repeated input matches, 35 out-of-state
records, 27 test/unnamed rejections and 161 ambiguous records held for review.
Only the 383 accepted new sites are included in this release snapshot.
Existing UUIDs, names, positions, verification, owners, source rows, reports and
photos are preserved. One existing fuel site gains EV classification through
its matched directory metadata, without editing its station row.

The adapted public dataset is versioned as
`backend/app/reference_data/ev_directory.json.gz` (57,730 bytes), SHA-256
`9f6758451f88d9cf8dd6246c534a6eb9fb4699bcb16d8081958186f223e69ac4`.
It has 399 bindings, retaining source keys, credits, licences and snapshot
dates. It excludes contributor profiles, comments, phone numbers and account
data. New station UUIDs are deterministic; future matching/replay retains old
UUIDs rather than treating changed source fields as permission to replace them.

The uncompressed adapted directory is also offered as a release asset:
`Octane-EV-Directory-0.3.6.json`. It is available under ODbL 1.0 with the retained
OCM CC BY 4.0 and OSM notices. Visible app credits link to sources, licence terms
and this download. See [source and licence notice](licenses/EV_DIRECTORY.md).
This data is used only in Octane; it is not uploaded into OpenStreetMap.

## Connector and freshness semantics

The backend reads the bounded versioned snapshot once in memory. Public station
queries still batch their database work; directory lookups add no database round
trip. `is_ev`, connector labels/counts/kW and existing restrictions are enriched.
New optional fields include `pricing`, `snapshot_date`, `source_updated_at`,
`listed_by` and per-provider `attributions`.

Reported CCS2, Type 2, CHAdeMO, GB/T, Bharat AC-001, Type 6, Indian 15A and other
connector records retain their actual source meaning. Unknown standards stay
unspecified; missing power is not calculated from voltage/current or copied from
the generic fuel catalogue. Conflicting quantities are left unspecified, never
summed across directories. Distinct reported power ratings can appear separately.
Opaque numeric access codes are not presented as public access. Existing mapped
access restrictions take precedence. Listed prices and dates are snapshots;
neither price, compatibility, physical existence nor charging availability is
guaranteed current. Directory agreement does not mark a station physically verified.

New station rows are active, unverified and ownerless, with `EV_INDIA` or `OCM`
provenance. The 183 public new electric-product associations are limited to explicit
CCS2/Type 2 evidence on new rows. They describe supported products, not stock or
available chargers; the existing report-based availability remains UNKNOWN.
No existing product association is edited.

## Migration, scale and verification

Alembic `20261221_08` only extends the existing station-source check constraint.
Readiness accepts revisions 07 and 08 during this additive rollout. Production
constraint expansion can precede code deployment without making the old service
unready; the revision ledger advances after the new service is live. No roles,
RLS, Auth settings, storage policies or paid resources change.

The exact append and product inserts were rehearsed against an isolated,
production-shaped public baseline, and rolled back. Guarded production batches
use the shared station advisory lock, table locks, original-row fingerprints,
identity/content checks and live proximity checks. They can resume exact matching
rows but never overwrite divergent identities. Source manifests and review SQL
are private local operational artifacts.

**428 backend tests passed.** 189 Flutter tests passed. Release checks passed as recorded below. Tests cover source selection, normalization, conflicts,
boundary/duplicate handling, repeatability, attribution, bounded reference loading,
two-query nearby enrichment and existing station/navigation behavior.
The local scale rehearsal represented the larger pre-filter candidate set (5,221 locations and 3,798 EV locations)
using nine map groups each, in approximately 1.2 KB per overview. This is a local
query benchmark, not an Android or production latency guarantee.

Physical device installation, charging and road-navigation testing remain pending.

## Final release evidence

The live map returned HTTP 200 with 450 EV locations, 1,873 total public locations,
and eight EV groups whose counts sum to 450. The adapted directory contains
connector records for 218 locations; existing OSM-only connector details remain.
Original station, OSM-source and original product fingerprints are unchanged.
Final direct details, attribution, nearby and direction checks are recorded in
the local rollout evidence. Automated suites: 428 backend and 189 Flutter passed.

APK v0.3.6+18: 95,466,166 bytes, SHA-256
`598a7ed210e3769a015f74c3f7ec43fd7147c9eb9c0c9e682daba40a8ce0e9df`.
Certificate SHA-256 is unchanged:
`49c0752b2fe2853e7ddcf5311d512c87aad1be4545468333b18eb9ac3ec888ab`.
Signature, package/version, non-debuggable status, unchanged permissions and
16 KB ZIP alignment passed. It updates newly signed v0.3.0–v0.3.5 installations;
the original Phase15 APK still needs a one-time uninstall.
