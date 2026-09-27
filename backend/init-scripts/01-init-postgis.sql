-- ==============================================================================
-- 01-init-postgis.sql
-- Octane Platform PostGIS Schema Initialization
-- Target: PostgreSQL 16+ with PostGIS 3.4+
-- ==============================================================================

-- 1. Enable Required Spatial and Cryptographic Extensions
CREATE EXTENSION IF NOT EXISTS "uuid-ossp";
CREATE EXTENSION IF NOT EXISTS "postgis";

-- 2. Mock Supabase auth schema if running standalone PostGIS container without Supabase
CREATE SCHEMA IF NOT EXISTS auth;
CREATE TABLE IF NOT EXISTS auth.users (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    email VARCHAR(255) UNIQUE,
    created_at TIMESTAMPTZ DEFAULT NOW()
);

-- 3. Users Profile Table
CREATE TABLE IF NOT EXISTS users (
    id UUID PRIMARY KEY REFERENCES auth.users(id) ON DELETE CASCADE,
    email VARCHAR(255) NOT NULL UNIQUE,
    name VARCHAR(255) NOT NULL,
    role VARCHAR(32) NOT NULL DEFAULT 'USER' CHECK (role IN ('USER', 'MODERATOR', 'ADMIN')),
    reputation_score INTEGER NOT NULL DEFAULT 0,
    total_reports INTEGER NOT NULL DEFAULT 0,
    verified_reports INTEGER NOT NULL DEFAULT 0,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- 4. Fuel Types Catalog (Database-driven normalized fuel products & EV charging)
CREATE TABLE IF NOT EXISTS fuel_types (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    code VARCHAR(32) NOT NULL UNIQUE,
    name VARCHAR(64) NOT NULL,
    category VARCHAR(32) NOT NULL CHECK (category IN ('CONVENTIONAL', 'GAS', 'ELECTRIC', 'PREMIUM_PETROL', 'ALTERNATIVE')),
    description TEXT,
    is_active BOOLEAN NOT NULL DEFAULT TRUE,
    display_order INTEGER NOT NULL DEFAULT 0,
    metadata JSONB DEFAULT '{}'::jsonb, -- Extensible for EV specs (e.g. connector types CCS2/Type 2, max kW)
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- 5. Fuel Stations Table
CREATE TABLE IF NOT EXISTS fuel_stations (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    name VARCHAR(255) NOT NULL,
    operator VARCHAR(128) NOT NULL,
    address TEXT NOT NULL,
    city VARCHAR(100) NOT NULL DEFAULT 'Navi Mumbai',
    state VARCHAR(100) NOT NULL DEFAULT 'Maharashtra',
    country VARCHAR(100) NOT NULL DEFAULT 'India',
    postal_code VARCHAR(20),
    location GEOGRAPHY(POINT, 4326) NOT NULL,
    is_verified BOOLEAN NOT NULL DEFAULT FALSE,
    verification_status VARCHAR(32) NOT NULL DEFAULT 'COMMUNITY_ADDED'
        CHECK (verification_status IN ('OFFICIAL', 'VERIFIED', 'COMMUNITY_ADDED', 'SUSPICIOUS')),
    created_by UUID REFERENCES users(id) ON DELETE SET NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- Spatial GIST Index for Stations
CREATE INDEX IF NOT EXISTS idx_fuel_stations_location ON fuel_stations USING GIST (location);
CREATE INDEX IF NOT EXISTS idx_fuel_stations_operator ON fuel_stations(operator);
CREATE INDEX IF NOT EXISTS idx_fuel_stations_city ON fuel_stations(city);

-- 6. Station to Fuel Types Many-to-Many Relationship
CREATE TABLE IF NOT EXISTS station_fuel_types (
    station_id UUID NOT NULL REFERENCES fuel_stations(id) ON DELETE CASCADE,
    fuel_type_id UUID NOT NULL REFERENCES fuel_types(id) ON DELETE CASCADE,
    is_available_product BOOLEAN NOT NULL DEFAULT TRUE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    PRIMARY KEY (station_id, fuel_type_id)
);

-- 7. Availability Reports Table (Time-Series Evidence Reports)
CREATE TABLE IF NOT EXISTS availability_reports (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    station_id UUID NOT NULL REFERENCES fuel_stations(id) ON DELETE CASCADE,
    user_id UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    reported_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    report_location GEOGRAPHY(POINT, 4326) NOT NULL,
    gps_accuracy_meters DOUBLE PRECISION NOT NULL,
    notes TEXT,
    verification_status VARCHAR(32) NOT NULL DEFAULT 'POSSIBLE'
        CHECK (verification_status IN ('VERIFIED', 'POSSIBLE', 'MISMATCH')),
    verification_distance_meters DOUBLE PRECISION NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_availability_reports_station_time ON availability_reports(station_id, reported_at DESC);
CREATE INDEX IF NOT EXISTS idx_availability_reports_user ON availability_reports(user_id);
CREATE INDEX IF NOT EXISTS idx_availability_reports_location ON availability_reports USING GIST (report_location);

-- 8. Availability Report Items (Per-Fuel Type Status in a single report)
CREATE TABLE IF NOT EXISTS availability_report_items (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    report_id UUID NOT NULL REFERENCES availability_reports(id) ON DELETE CASCADE,
    fuel_type_id UUID NOT NULL REFERENCES fuel_types(id) ON DELETE RESTRICT,
    status VARCHAR(32) NOT NULL CHECK (status IN ('AVAILABLE', 'UNAVAILABLE', 'LIMITED', 'UNKNOWN')),
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    UNIQUE(report_id, fuel_type_id)
);

-- 9. Geotagged Photographic Images Table
CREATE TABLE IF NOT EXISTS images (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    user_id UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    station_id UUID REFERENCES fuel_stations(id) ON DELETE SET NULL,
    report_id UUID REFERENCES availability_reports(id) ON DELETE SET NULL,
    storage_bucket VARCHAR(64) NOT NULL,
    storage_path TEXT NOT NULL,
    file_name VARCHAR(255) NOT NULL,
    mime_type VARCHAR(64) NOT NULL,
    file_size_bytes BIGINT NOT NULL,
    capture_location GEOGRAPHY(POINT, 4326) NOT NULL,
    gps_accuracy_meters DOUBLE PRECISION NOT NULL,
    captured_at TIMESTAMPTZ NOT NULL,
    uploaded_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_images_station ON images(station_id);
CREATE INDEX IF NOT EXISTS idx_images_report ON images(report_id);
CREATE UNIQUE INDEX IF NOT EXISTS uq_images_report_id_not_null
    ON images(report_id) WHERE report_id IS NOT NULL;
CREATE INDEX IF NOT EXISTS idx_images_location ON images USING GIST (capture_location);

-- 10. Materialized or Computed View: Station Current Availability with Decay
CREATE OR REPLACE VIEW station_current_availability AS
WITH ranked_reports AS (
    SELECT 
        r.id AS report_id,
        r.station_id,
        r.reported_at,
        r.verification_status AS report_verification,
        i.fuel_type_id,
        i.status AS fuel_status,
        ROW_NUMBER() OVER(
            PARTITION BY r.station_id, i.fuel_type_id 
            ORDER BY r.reported_at DESC
        ) as rn
    FROM availability_reports r
    JOIN availability_report_items i ON r.id = i.report_id
)
SELECT 
    station_id,
    fuel_type_id,
    fuel_status,
    reported_at,
    report_verification,
    report_id,
    CASE 
        WHEN reported_at >= NOW() - INTERVAL '30 minutes' THEN 'FRESH'
        WHEN reported_at >= NOW() - INTERVAL '2 hours' THEN 'RECENT'
        WHEN reported_at >= NOW() - INTERVAL '6 hours' THEN 'AGING'
        ELSE 'STALE'
    END AS freshness
FROM ranked_reports
WHERE rn = 1;
