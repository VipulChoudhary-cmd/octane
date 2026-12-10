-- ==============================================================================
-- 02-seed-data.sql
-- Seed Normalized Fuel Catalog and Baseline Nerul, Navi Mumbai Stations
-- ==============================================================================

-- 1. Insert Normalized Database-Driven Fuel Products
INSERT INTO fuel_types (id, code, name, category, description, is_active, display_order, metadata) VALUES
    ('00000000-0000-0000-0000-000000000001', 'PETROL', 'Petrol (Regular)', 'CONVENTIONAL', 'Standard unleaded petrol (RON 91)', TRUE, 1, '{}'::jsonb),
    ('00000000-0000-0000-0000-000000000002', 'DIESEL', 'Diesel (Regular)', 'CONVENTIONAL', 'Ultra-low sulfur automotive diesel', TRUE, 2, '{}'::jsonb),
    ('00000000-0000-0000-0000-000000000003', 'CNG', 'Compressed Natural Gas (CNG)', 'GAS', 'Automotive CNG for dual-fuel/commercial vehicles', TRUE, 3, '{}'::jsonb),
    ('00000000-0000-0000-0000-000000000004', 'EV_FAST_DC', 'EV Fast Charging (DC)', 'ELECTRIC', 'High power DC fast charging stations', TRUE, 4, '{"connector_types": ["CCS2", "GB/T"], "max_kw": 60}'::jsonb),
    ('00000000-0000-0000-0000-000000000005', 'EV_SLOW_AC', 'EV Destination Charging (AC)', 'ELECTRIC', 'Level 2 Type 2 AC chargers', TRUE, 5, '{"connector_types": ["Type 2"], "max_kw": 22}'::jsonb),
    ('00000000-0000-0000-0000-000000000006', 'XP95', 'IndianOil XP95', 'PREMIUM_PETROL', '95 Octane premium petrol by Indian Oil', TRUE, 6, '{"octane_rating": 95}'::jsonb),
    ('00000000-0000-0000-0000-000000000007', 'XP100', 'IndianOil XP100', 'PREMIUM_PETROL', '100 Octane ultra-premium petrol by Indian Oil', TRUE, 7, '{"octane_rating": 100}'::jsonb),
    ('00000000-0000-0000-0000-000000000008', 'POWER95', 'HPCL Power 95', 'PREMIUM_PETROL', '95 Octane branded petrol by Hindustan Petroleum', TRUE, 8, '{"octane_rating": 95}'::jsonb),
    ('00000000-0000-0000-0000-000000000009', 'SPEED97', 'BPCL Speed 97', 'PREMIUM_PETROL', '97 Octane premium petrol by Bharat Petroleum', TRUE, 9, '{"octane_rating": 97}'::jsonb)
ON CONFLICT (code) DO UPDATE 
SET name = EXCLUDED.name,
    category = EXCLUDED.category,
    description = EXCLUDED.description,
    metadata = EXCLUDED.metadata;

-- 2. Insert unverified development examples. Existing records keep their flags.
-- Note: ST_SetSRID(ST_MakePoint(Longitude, Latitude), 4326)::geography
INSERT INTO fuel_stations (id, name, operator, address, city, state, country, postal_code, location, is_verified, verification_status, source) VALUES
    (
        '10000000-0000-0000-0000-000000000001',
        'Indian Oil Auto Care Centre',
        'Indian Oil',
        'Plot No 14, Sector 20, Nerul West, Near Railway Station',
        'Navi Mumbai',
        'Maharashtra',
        'India',
        '400706',
        ST_SetSRID(ST_MakePoint(73.01625, 19.03305), 4326)::geography,
        FALSE,
        'COMMUNITY_ADDED',
        'SEED'
    ),
    (
        '10000000-0000-0000-0000-000000000002',
        'Bharat Petroleum LP Fuel Point',
        'Bharat Petroleum',
        'Sion-Panvel Highway, Near LP Bus Stop, Nerul East',
        'Navi Mumbai',
        'Maharashtra',
        'India',
        '400706',
        ST_SetSRID(ST_MakePoint(73.01802, 19.02851), 4326)::geography,
        FALSE,
        'COMMUNITY_ADDED',
        'SEED'
    ),
    (
        '10000000-0000-0000-0000-000000000003',
        'HPCL Palm Beach Fuel Station',
        'Hindustan Petroleum',
        'Sector 19A, Palm Beach Road, Nerul West',
        'Navi Mumbai',
        'Maharashtra',
        'India',
        '400706',
        ST_SetSRID(ST_MakePoint(73.02105, 19.04102), 4326)::geography,
        FALSE,
        'COMMUNITY_ADDED',
        'SEED'
    ),
    (
        '10000000-0000-0000-0000-000000000004',
        'Mahanagar Gas CNG Dispensing Station',
        'Mahanagar Gas Limited',
        'MIDC Industrial Area, Near Sector 15, Nerul',
        'Navi Mumbai',
        'Maharashtra',
        'India',
        '400706',
        ST_SetSRID(ST_MakePoint(73.01201, 19.03603), 4326)::geography,
        FALSE,
        'COMMUNITY_ADDED',
        'SEED'
    )
ON CONFLICT (id) DO NOTHING;

-- 3. Link Stations with Offered Fuel Products
-- Station 1: IOCL Sector 20 offers Petrol, Diesel, XP95, CNG
INSERT INTO station_fuel_types (station_id, fuel_type_id) VALUES
    ('10000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000001'), -- Petrol
    ('10000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000002'), -- Diesel
    ('10000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000003'), -- CNG
    ('10000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000006')  -- XP95
ON CONFLICT DO NOTHING;

-- Station 2: BPCL LP offers Petrol, Diesel, Speed97
INSERT INTO station_fuel_types (station_id, fuel_type_id) VALUES
    ('10000000-0000-0000-0000-000000000002', '00000000-0000-0000-0000-000000000001'), -- Petrol
    ('10000000-0000-0000-0000-000000000002', '00000000-0000-0000-0000-000000000002'), -- Diesel
    ('10000000-0000-0000-0000-000000000002', '00000000-0000-0000-0000-000000000009')  -- Speed97
ON CONFLICT DO NOTHING;

-- Station 3: HPCL Palm Beach offers Petrol, Diesel, Power95, EV Fast DC Charging
INSERT INTO station_fuel_types (station_id, fuel_type_id) VALUES
    ('10000000-0000-0000-0000-000000000003', '00000000-0000-0000-0000-000000000001'), -- Petrol
    ('10000000-0000-0000-0000-000000000003', '00000000-0000-0000-0000-000000000002'), -- Diesel
    ('10000000-0000-0000-0000-000000000003', '00000000-0000-0000-0000-000000000004'), -- EV Fast DC
    ('10000000-0000-0000-0000-000000000003', '00000000-0000-0000-0000-000000000008')  -- Power95
ON CONFLICT DO NOTHING;

-- Station 4: MGL CNG offers CNG
INSERT INTO station_fuel_types (station_id, fuel_type_id) VALUES
    ('10000000-0000-0000-0000-000000000004', '00000000-0000-0000-0000-000000000003')  -- CNG
ON CONFLICT DO NOTHING;
