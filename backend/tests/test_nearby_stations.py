"""PostGIS-backed coverage for nearby station discovery.

Set TEST_DATABASE_URL to a disposable PostgreSQL/PostGIS database initialized with
the repository SQL scripts before running these integration tests.
"""

import os
import uuid

import pytest
from fastapi.testclient import TestClient
from httpx import ASGITransport, AsyncClient
from sqlalchemy.ext.asyncio import async_sessionmaker, create_async_engine

from app.api.deps import get_db
from app.main import app

TEST_STATION_ID = "10000000-0000-0000-0000-000000000001"
PETROL_ID = "00000000-0000-0000-0000-000000000001"


def test_nearby_endpoint_is_in_openapi():
    assert "/api/v1/stations/nearby" in app.openapi()["paths"]


@pytest.fixture
async def client():
    database_url = os.getenv("TEST_DATABASE_URL")
    if not database_url:
        pytest.skip("Set TEST_DATABASE_URL to run PostGIS integration tests")
    engine = create_async_engine(database_url)
    sessions = async_sessionmaker(engine, expire_on_commit=False)

    async def override_get_db():
        async with sessions() as session:
            yield session

    app.dependency_overrides[get_db] = override_get_db
    try:
        async with AsyncClient(transport=ASGITransport(app=app), base_url="http://test") as c:
            yield c
    finally:
        app.dependency_overrides.pop(get_db, None)
        await engine.dispose()


@pytest.mark.asyncio
async def test_nearby_seeded_stations_distance_order_radius_fuels_and_unknown(client):
    response = await client.get(
        "/api/v1/stations/nearby",
        params={"latitude": 19.0330, "longitude": 73.0160, "radius_m": 5000},
    )
    assert response.status_code == 200, response.text
    stations = response.json()["stations"]
    assert stations
    assert stations[0]["id"] == TEST_STATION_ID
    distances = [station["distance_m"] for station in stations]
    assert distances == sorted(distances)
    assert all(0 <= distance <= 5000 for distance in distances)
    assert stations[0]["latitude"] == pytest.approx(19.03305, abs=1e-5)
    assert stations[0]["longitude"] == pytest.approx(73.01625, abs=1e-5)
    assert stations[0]["brand"] == "Indian Oil"
    assert 10 < stations[0]["distance_m"] < 50
    assert any(fuel["id"] == PETROL_ID for fuel in stations[0]["fuel_types"])
    for station in stations:
        for fuel in station["fuel_types"]:
            assert fuel["availability_status"] == "UNKNOWN"
            assert fuel["freshness"] is None
            assert fuel["reported_at"] is None


@pytest.mark.asyncio
async def test_radius_excludes_stations_and_empty_result(client):
    response = await client.get(
        "/api/v1/stations/nearby",
        params={"latitude": 19.0330, "longitude": 73.0160, "radius_m": 1},
    )
    assert response.status_code == 200, response.text
    assert response.json()["stations"] == []

    response = await client.get(
        "/api/v1/stations/nearby",
        params={"latitude": 0, "longitude": 0, "radius_m": 100},
    )
    assert response.status_code == 200, response.text
    assert response.json()["stations"] == []


@pytest.mark.parametrize(
    ("latitude", "longitude"), [(90.1, 0), (-90.1, 0), (0, 180.1), (0, -180.1)]
)
def test_invalid_coordinates_are_rejected(latitude, longitude):
    with TestClient(app) as api:
        response = api.get(
            "/api/v1/stations/nearby",
            params={"latitude": latitude, "longitude": longitude},
        )
    assert response.status_code == 422


@pytest.mark.asyncio
async def test_reported_availability_and_freshness_are_returned(client):
    """Exercise the existing current-availability view using a disposable seeded test row."""
    from sqlalchemy import text

    database_url = os.getenv("TEST_DATABASE_URL")
    if not database_url:
        pytest.skip("Set TEST_DATABASE_URL to run PostGIS integration tests")
    engine = create_async_engine(database_url)
    user_id = uuid.uuid4()
    report_id = uuid.uuid4()
    async with engine.begin() as connection:
        await connection.execute(
            text("INSERT INTO auth.users (id, email) VALUES (:id, :email)"),
            {"id": user_id, "email": f"{user_id}@octane-test.invalid"},
        )
        await connection.execute(
            text("INSERT INTO users (id, email, name) VALUES (:id, :email, 'Integration Test')"),
            {"id": user_id, "email": f"{user_id}@octane-test.invalid"},
        )
        await connection.execute(
            text("""INSERT INTO availability_reports
                (id, station_id, user_id, report_location, gps_accuracy_meters,
                 verification_distance_meters, verification_status)
                VALUES (:id, :station_id, :user_id,
                 ST_SetSRID(ST_MakePoint(73.01625, 19.03305),4326)::geography,
                 5, 0, 'VERIFIED')"""),
            {"id": report_id, "station_id": TEST_STATION_ID, "user_id": user_id},
        )
        await connection.execute(
            text("""INSERT INTO availability_report_items (report_id, fuel_type_id, status)
                VALUES (:report_id, :fuel_type_id, 'AVAILABLE')"""),
            {"report_id": report_id, "fuel_type_id": PETROL_ID},
        )
    try:
        response = await client.get(
            "/api/v1/stations/nearby",
            params={"latitude": 19.0330, "longitude": 73.0160, "radius_m": 1000},
        )
        assert response.status_code == 200, response.text
        station = next(s for s in response.json()["stations"] if s["id"] == TEST_STATION_ID)
        petrol = next(f for f in station["fuel_types"] if f["id"] == PETROL_ID)
        assert petrol["availability_status"] == "AVAILABLE"
        assert petrol["freshness"] == "FRESH"
        assert petrol["reported_at"] is not None
    finally:
        async with engine.begin() as connection:
            await connection.execute(text("DELETE FROM auth.users WHERE id = :id"), {"id": user_id})
        await engine.dispose()
