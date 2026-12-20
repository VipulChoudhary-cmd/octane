# Local OSM import artifacts

For statewide extraction, bounded map loading and the verified production import,
see [Maharashtra mapping](../../../docs/MAHARASHTRA_MAPPING.md). The dated Geofabrik
extract and complete official OSM boundary are reused offline; generated PBFs,
XML, GeoJSON, snapshots, review SQL and reports remain ignored local evidence.

For Navi Mumbai-wide coverage, use `--area navi-mumbai`; see the
[regional workflow and local results](../../../docs/NAVI_MUMBAI_COVERAGE.md).
Named-area imports preserve existing station fields, source records and offerings
on replay. The historical no-area import can update source metadata.

For the insert-only Sanpada and Seawoods workflow, see the [Phase 15.1 report](../../../docs/PHASE_15_1_GEOGRAPHICAL_EXPANSION_REPORT.md).

Generated snapshots and machine-readable planning/apply/repeat reports are ignored.
They may be reproduced with the CLI documented in the root README. Synthetic
fixtures under `tests/fixtures/osm` are tracked and clearly labeled. The root
`OSM_NERUL_IMPORT_REPORT.md` records the real retrieval outcome. Do not publish
backups or private contributor information with import reports.

OpenStreetMap data: © OpenStreetMap contributors, [ODbL 1.0](https://www.openstreetmap.org/copyright).
Public use/distribution of an adapted database may require an ODbL offer of that
database (or qualifying alteration files) and share-alike terms. Review the
[license](https://opendatacommons.org/licenses/odbl/1-0/) before publication.
