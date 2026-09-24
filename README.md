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
