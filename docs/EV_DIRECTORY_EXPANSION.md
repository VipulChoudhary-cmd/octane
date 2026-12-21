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
The final plan excludes 625 private/residential name or address records, 44
restricted merged-directory access records, 29 restricted OCM access records,
three private/residential OCM records and seven nearby conflicting records. Missing access information is
not advertised as unrestricted access.

Eighty-seven rows from the early import batches are retained internally after the
database tool declined cleanup deletion. They are excluded from public map and
nearby counts, station details, directions and duplicate endpoints. Their
identifiers are in `excluded_ev_ids.json`; the public dataset omits them and
the APK also excludes old cached copies. No user content or original station
row is deleted. Public totals intentionally omit these 87 internal rows.

## Reconciliation and provenance

`python -m scripts.import_ev_directories --help` describes the offline planner.
It validates numeric coordinates and checks the complete Maharashtra state
polygon, including Vidarbha. It rejects test/unnamed/planned records, preserves
stable source keys, uses a spatial grid, and conservatively reconciles names,
operators and distances against the existing station baseline and the input.
Inactive or ambiguous nearby EV/unknown records remain for review. Proximity
alone does not establish an operator match or authorise overwriting a site.

The reviewed plan has **3,132 new locations** (3,129 from the merged India
directory and three additional OCM sites), **18 existing sites enriched**,
59 repeated/coincident input records reconciled, 39 records outside the state
polygon, 27 rejected test/unnamed records and 181 ambiguous records held for
review. Existing UUIDs, names, positions, verification, owners, source rows,
reports and photographs are preserved. One existing fuel site gains EV
classification through its matched directory record, without editing its row.

The adapted public dataset is versioned as
`backend/app/reference_data/ev_directory.json.gz` (458,015 bytes), SHA-256
`a48068a506a51a20a8a36f2b1aa82f801e12801bbfc197f7ba50c1a1784fc79d`.
It has 3,150 bindings, retaining source keys, credits, licences and snapshot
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
provenance. The 1,458 new electric-product associations are limited to explicit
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

**428 backend tests passed.** 189 Flutter tests passed. Final release checks are recorded below after completion. Tests cover source selection, normalization, conflicts,
boundary/duplicate handling, repeatability, attribution, bounded reference loading,
two-query nearby enrichment and existing station/navigation behavior.
The local scale rehearsal represented the larger pre-filter candidate set (5,221 locations and 3,798 EV locations)
using nine map groups each, in approximately 1.2 KB per overview. This is a local
query benchmark, not an Android or production latency guarantee.

Physical device installation, charging and road-navigation testing remain pending.
