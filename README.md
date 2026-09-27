# Octane — Crowdsourced Fuel Station Mapping & Availability Platform

Octane is a cross-platform mobile application and geospatial platform designed for **Android and iOS**, initially focused on **Nerul, Navi Mumbai, Maharashtra, India**.

Octane empowers communities to collaboratively map fuel stations, track real-time availability across conventional, gas, electric (EV), and high-octane premium fuels, and verify reports using geotagged photographic evidence with geodetic spatial verification.

---

## Technology Stack

- **Mobile Client**: Flutter (Dart) + Riverpod + GoRouter + MapLibre + Drift (SQLite) + Dio
- **Backend API**: FastAPI (Python 3.11+) + Pydantic v2 + SQLAlchemy 2.0 + GeoAlchemy2 + Alembic
- **Database & Spatial Engine**: PostgreSQL 16 + PostGIS (`GEOGRAPHY(POINT, 4326)` with GIST spatial indexing)
- **Identity & Object Storage**: Supabase Auth + Supabase Storage (S3-compatible bucket storage)

---

## Geographic Verification Engine & Configurable Thresholds

Geographic validation uses PostGIS geodetic distance calculations (`ST_Distance`) with dynamic GPS accuracy factoring:

$$\text{Effective Distance} = \max(0, \text{ST\_Distance}(\text{station}, \text{report}) - \text{gps\_accuracy})$$

- **VERIFIED**: $\text{Effective Distance} \le \text{VERIFIED\_DISTANCE\_M}$ (Default: `50.0m`)
- **POSSIBLE**: $\text{Effective Distance} \le \text{POSSIBLE\_DISTANCE\_M}$ (Default: `150.0m`)
- **MISMATCH**: $\text{Effective Distance} > \text{POSSIBLE\_DISTANCE\_M}$
- **DUPLICATE WARNING**: Pre-creation station proximity check at `DUPLICATE_WARNING_DISTANCE_M` (Default: `50.0m`)

All thresholds are fully configurable via `.env` without modifying business logic.

---

## Normalized Fuel Types Architecture

Fuel types are completely database-driven via the `fuel_types` table. Neither products (e.g., XP95, XP100, Power95, Speed97) nor categories are hard-coded into application control flows. 

Supported categories:
- `CONVENTIONAL` (Petrol, Diesel)
- `GAS` (CNG)
- `ELECTRIC` (EV Charging with extensible connector/power metadata)
- `PREMIUM_PETROL` (High-octane commercial products)

---

## Phase 1 Status

Phase 1 establishes the repository architecture, foundational models, database schemas, PostGIS initialization scripts, and health probes:

- [x] Repository and directory structure
- [x] Docker Compose with PostgreSQL 16 + PostGIS 3.4
- [x] PostGIS schema DDL with GIST indexes and views (`backend/init-scripts/01-init-postgis.sql`)
- [x] Seed data for Nerul, Navi Mumbai (`backend/init-scripts/02-seed-data.sql`)
- [x] SQLAlchemy 2.0 declarative models for all entities
- [x] FastAPI application foundation with `/health` and `/api/v1/health`
- [x] Configurable settings via Pydantic Settings
- [x] Flutter foundation structure with dependencies, theming, config, and entry points

---

## Quickstart (Development)

### 1. Start Database
```bash
docker compose up -d db
```

### 2. Run Backend
```bash
cd backend
python -m venv venv
# Windows:
.\venv\Scripts\activate
# Linux/Mac:
source venv/bin/activate

pip install -r requirements.txt
uvicorn app.main:app --reload --port 8000
```
Open [http://localhost:8000/docs](http://localhost:8000/docs) for the interactive Swagger API documentation.

### Phase 4: Report photo evidence

The availability report sheet accepts one optional JPEG, PNG, or WebP image from the
camera or gallery. The report is created first; the image is then uploaded separately
to `POST /api/v1/reports/{report_id}/images`. A failed image upload leaves the report
submitted and offers an image-only retry, so retrying does not create another report.
Station evidence is available at `GET /api/v1/stations/{station_id}/images`, report
evidence at `GET /api/v1/reports/{report_id}/images`, and each image is served from
`GET /api/v1/images/{image_id}`. API responses contain stable IDs and API URLs, not
filesystem paths. Evidence entries include the associated report time, fuel,
availability, verification status, and freshness so older photos are not presented as
current availability.

The backend validates decoded image content (not the supplied filename or MIME
header), permits JPEG/PNG/WebP up to 8 MiB and 40 megapixels by default, normalizes
the image to remove EXIF metadata, and uses the backend-validated report coordinates
as the evidence location. Original EXIF GPS and timestamps are not trusted or stored.
The storage directory and limits can be set with `IMAGE_STORAGE_DIR`,
`IMAGE_MAX_FILE_SIZE_BYTES`, `IMAGE_MAX_PIXELS`, and `IMAGE_ALLOWED_MIME_TYPES`.
Docker Compose mounts `IMAGE_STORAGE_DIR` as the named `octane_uploads` volume, so
recreating the backend container preserves uploads. Do not change the configured
container mount path without updating the Compose volume target as well. When
running the backend directly on the host, the default upload directory is under the
operating system's temporary directory; set `IMAGE_STORAGE_DIR` to another private,
non-source directory if you need it to persist.

Apply the additive one-image-per-report index to an existing database without
recreating it:

```bash
docker compose build backend
docker compose up -d backend
docker compose exec backend alembic upgrade head
```

The SQL initialization script creates the same index for new databases. The Alembic
migration only adds the index; it does not reset station or report data. Before
applying it to a database that may already contain evidence rows, check for multiple
non-null `report_id` values per report, since Phase 4 allows one image per report.

Local filesystem storage and public image retrieval are development-prototype
choices, not a complete production storage/security design. The API currently follows
the existing unauthenticated development reporter model. Before public production
use, tie uploads and retrieval authorization to accounts, add moderation/retention
controls, and implement the `ImageStorage` interface with an object-storage adapter
while keeping the stable image API. There is no external storage account or API key
requirement in this phase. To remove development uploads, stop the containers and
remove only the `octane_uploads` volume after confirming the evidence is disposable;
do not remove `octane_pgdata` as part of image cleanup. To discard all development
photo uploads, stop the backend, remove only its named volume, then restart it:

```bash
docker compose stop backend
docker volume rm octane_uploads
docker compose up -d backend
```

#### Physical Android smoke test

On the Redmi Note 8 Pro, install the debug APK. The default `API_BASE_URL`
(`http://10.0.2.2:8000/api/v1`) is for an Android emulator; for a physical phone,
build with `--dart-define=API_BASE_URL=<phone-reachable-backend-url>/api/v1` and make
sure the backend is reachable from the phone. The current Android target is API 36
and the manifest does not opt into cleartext traffic, so use an HTTPS backend URL for
this check (or an already-approved debug network policy if using a plain HTTP LAN
server). Open a station, submit one availability
report with a camera photo, and verify the photo preview, report confirmation, and
evidence thumbnail/detail after reopening the station. Repeat with a gallery
selection. Check the map street style and attribution control, station markers, GPS
location, station details, and availability values. Deny camera access and confirm
the app remains usable; try an invalid or oversized file; then disconnect the network
during image upload, reconnect, and use **Retry photo upload**. Confirm the report
count remains one and the photo appears without submitting another report. Flutter
and backend automated tests do not replace this on-device check.

### 3. Healthcheck
```bash
curl http://localhost:8000/health
```
Expected response:
```json
{
  "status": "healthy",
  "service": "octane-backend",
  "version": "0.1.0",
  "environment": "development",
  "timestamp": "2026-09-23T09:12:00Z"
}
```
