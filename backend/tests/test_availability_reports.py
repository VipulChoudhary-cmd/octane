"""Availability report unit checks and optional PostGIS integration coverage.

Integration cases use TEST_DATABASE_URL and the repository init/seed SQL scripts.
"""

import os
import uuid

import pytest
from httpx import ASGITransport, AsyncClient
from fastapi import Depends
from sqlalchemy import text
from sqlalchemy.ext.asyncio import async_sessionmaker, create_async_engine

from app.api.deps import get_current_user, get_db
from app.core.config import settings
from app.core.constants import VerificationStatus
from app.main import app
from app.services.profiles import resolve_profile

STATION_ID = "10000000-0000-0000-0000-000000000001"
PETROL_ID = "00000000-0000-0000-0000-000000000001"


def test_report_endpoint_is_in_openapi():
    assert "/api/v1/reports/availability" in app.openapi()["paths"]


def test_effective_distance_and_verification_use_configured_thresholds():
    assert settings.calculate_effective_distance(60, 15) == 45
    assert settings.evaluate_verification_status(60, 15) == VerificationStatus.VERIFIED
    assert settings.evaluate_verification_status(100, 10) == VerificationStatus.POSSIBLE
    assert settings.evaluate_verification_status(200, 10) == VerificationStatus.MISMATCH


@pytest.mark.parametrize(
    ("latitude", "longitude"),
    [(90.1, 0), (-90.1, 0), (0, 180.1), (0, -180.1)],
)
def test_invalid_coordinates_are_rejected_by_request_schema(latitude, longitude):
    from app.schemas.report import AvailabilityReportCreate
    from pydantic import ValidationError

    with pytest.raises(ValidationError):
        AvailabilityReportCreate(
            station_id=STATION_ID,
            fuel_type_id=PETROL_ID,
            availability_status="AVAILABLE",
            latitude=latitude,
            longitude=longitude,
        )


@pytest.fixture
async def report_client():
    database_url = os.getenv("TEST_DATABASE_URL")
    if not database_url:
        pytest.skip("Set TEST_DATABASE_URL to run PostGIS integration tests")
    engine = create_async_engine(database_url)
    sessions = async_sessionmaker(engine, expire_on_commit=False)

    async def override_get_db():
        async with sessions() as session:
            yield session

    subject = uuid.uuid4()

    async def authenticated_test_user(db=Depends(get_db)):
        return await resolve_profile(db, {"sub": str(subject), "email": f"{subject}@tests.invalid"})

    app.dependency_overrides[get_db] = override_get_db
    app.dependency_overrides[get_current_user] = authenticated_test_user
    try:
        async with AsyncClient(transport=ASGITransport(app=app), base_url="http://test") as client:
            yield client, engine
    finally:
        app.dependency_overrides.pop(get_db, None)
        app.dependency_overrides.pop(get_current_user, None)
        await engine.dispose()


async def _create_station(engine):
    station_id = uuid.uuid4()
    async with engine.begin() as connection:
        await connection.execute(
            text("""INSERT INTO fuel_stations
                (id, name, operator, address, location, verification_status)
                VALUES (:id, 'Report Test Station', 'Test Operator', 'Test address',
                ST_SetSRID(ST_MakePoint(73.01625, 19.03305), 4326)::geography, 'VERIFIED')"""),
            {"id": station_id},
        )
        await connection.execute(
            text("""INSERT INTO station_fuel_types (station_id, fuel_type_id)
                VALUES (:station_id, :fuel_id)"""),
            {"station_id": station_id, "fuel_id": PETROL_ID},
        )
    return station_id


async def _delete_station(engine, station_id):
    async with engine.begin() as connection:
        await connection.execute(
            text("DELETE FROM fuel_stations WHERE id = :station_id"),
            {"station_id": station_id},
        )


def _payload(station_id, **changes):
    return {
        "station_id": str(station_id),
        "fuel_type_id": PETROL_ID,
        "availability_status": "AVAILABLE",
        "latitude": 19.03305,
        "longitude": 73.01625,
        "gps_accuracy_meters": 5,
        **changes,
    }


@pytest.mark.asyncio
async def test_valid_report_is_persisted_and_becomes_current(report_client):
    client, engine = report_client
    station_id = await _create_station(engine)
    try:
        response = await client.post(
            "/api/v1/reports/availability",
            json=_payload(station_id, availability_status="UNAVAILABLE"),
        )
        assert response.status_code == 201, response.text
        body = response.json()
        assert body["station_id"] == str(station_id)
        assert body["fuel_type_id"] == PETROL_ID
        assert body["availability_status"] == "UNAVAILABLE"
        assert body["verification_result"] == "VERIFIED"
        assert body["distance_from_station_meters"] < 1
        assert body["current_availability"]["availability_status"] == "UNAVAILABLE"
        assert body["current_availability"]["freshness"] == "FRESH"
        async with engine.connect() as connection:
            count = await connection.scalar(
                text("SELECT count(*) FROM availability_reports WHERE id = :id"),
                {"id": body["id"]},
            )
        assert count == 1
    finally:
        await _delete_station(engine, station_id)


@pytest.mark.asyncio
async def test_invalid_station_and_fuel_are_rejected(report_client):
    client, engine = report_client
    missing_station = await client.post(
        "/api/v1/reports/availability", json=_payload(uuid.uuid4())
    )
    assert missing_station.status_code == 404

    station_id = await _create_station(engine)
    try:
        missing_fuel = await client.post(
            "/api/v1/reports/availability",
            json=_payload(station_id, fuel_type_id=str(uuid.uuid4())),
        )
        assert missing_fuel.status_code == 404
    finally:
        await _delete_station(engine, station_id)


@pytest.mark.asyncio
async def test_far_or_low_accuracy_report_is_rejected(report_client):
    client, engine = report_client
    station_id = await _create_station(engine)
    try:
        far = await client.post(
            "/api/v1/reports/availability",
            json=_payload(station_id, latitude=19.0400, longitude=73.01625),
        )
        assert far.status_code == 422
        poor_accuracy = await client.post(
            "/api/v1/reports/availability",
            json=_payload(station_id, gps_accuracy_meters=36),
        )
        assert poor_accuracy.status_code == 422
    finally:
        await _delete_station(engine, station_id)


@pytest.mark.asyncio
async def test_gps_accuracy_adjusts_station_verification(report_client):
    client, engine = report_client
    station_id = await _create_station(engine)
    try:
        # About 63 m raw distance; subtracting 15 m accuracy yields VERIFIED (<= 50 m).
        response = await client.post(
            "/api/v1/reports/availability",
            json=_payload(
                station_id,
                longitude=73.01625 + 0.0006,
                gps_accuracy_meters=15,
            ),
        )
        assert response.status_code == 201, response.text
        assert response.json()["verification_result"] == "VERIFIED"
        assert 50 < response.json()["distance_from_station_meters"] < 70
    finally:
        await _delete_station(engine, station_id)


@pytest.mark.asyncio
async def test_matching_recent_duplicate_is_rejected(report_client):
    client, engine = report_client
    station_id = await _create_station(engine)
    try:
        first = await client.post("/api/v1/reports/availability", json=_payload(station_id))
        assert first.status_code == 201, first.text
        second = await client.post("/api/v1/reports/availability", json=_payload(station_id))
        assert second.status_code == 409
    finally:
        await _delete_station(engine, station_id)


@pytest.mark.asyncio
async def test_expired_duplicate_window_allows_a_new_report(report_client):
    client, engine = report_client
    station_id = await _create_station(engine)
    try:
        first = await client.post('/api/v1/reports/availability', json=_payload(station_id))
        assert first.status_code == 201, first.text
        async with engine.begin() as db:
            await db.execute(
                text("UPDATE availability_reports SET reported_at=NOW()-make_interval(mins => :minutes) WHERE id=:id"),
                {'minutes': settings.DUPLICATE_REPORT_WINDOW_MINUTES + 1, 'id': first.json()['id']},
            )
        second = await client.post('/api/v1/reports/availability', json=_payload(station_id))
        assert second.status_code == 201, second.text
        assert second.json()['id'] != first.json()['id']
    finally:
        await _delete_station(engine, station_id)


@pytest.mark.asyncio
async def test_valid_but_unoffered_fuel_is_rejected(report_client):
    client, engine = report_client
    station_id = await _create_station(engine)
    try:
        response = await client.post('/api/v1/reports/availability', json=_payload(
            station_id, fuel_type_id='00000000-0000-0000-0000-000000000002'))
        assert response.status_code == 422, response.text
        assert 'not offered' in response.json()['detail']
    finally:
        await _delete_station(engine, station_id)


@pytest.mark.asyncio
async def test_possible_distance_report_uses_postgis_threshold(report_client):
    client, engine = report_client
    station_id = await _create_station(engine)
    try:
        response = await client.post('/api/v1/reports/availability', json=_payload(
            station_id, longitude=73.01625 + 0.001, gps_accuracy_meters=5))
        assert response.status_code == 201, response.text
        assert response.json()['verification_result'] == 'POSSIBLE'
    finally:
        await _delete_station(engine, station_id)
