"""Phase 6 API/spatial tests. Real PostGIS, isolated TEST_DATABASE_URL, synthetic JWTs."""

from datetime import datetime, timedelta, timezone
import os
import uuid

from httpx import ASGITransport, AsyncClient
from jose import jwt
import pytest
from pydantic import ValidationError
from sqlalchemy import select, text
from sqlalchemy.engine import make_url
from sqlalchemy.ext.asyncio import async_sessionmaker, create_async_engine

from app.api.deps import get_db
from app.core.config import Settings, settings
from app.main import app
from app.models.fuel_station import FuelStation
from app.models.station_fuel_type import StationFuelType
from app.models.user import User
from app.schemas.station import StationCreate
from app.services.station_contributions import normalized

PETROL = "00000000-0000-0000-0000-000000000001"
DIESEL = "00000000-0000-0000-0000-000000000002"
LAT, LON = 19.049, 73.027  # Inside development area, away from bootstrap seeds.


def payload(**changes):
    return dict(name="Community Test Station", brand="Test Operator", address="Sector test, Nerul",
                latitude=LAT, longitude=LON, reporter_latitude=LAT, reporter_longitude=LON,
                gps_accuracy_meters=5, fuel_type_ids=[PETROL, DIESEL]) | changes


@pytest.mark.parametrize("changes", [
    {"latitude": 91}, {"longitude": -181}, {"reporter_latitude": -91}, {"reporter_longitude": 181},
    {"latitude": float("nan")}, {"gps_accuracy_meters": float("inf")},
    {"gps_accuracy_meters": 0}, {"gps_accuracy_meters": -1},
    {"name": " "}, {"name": "x" * 256}, {"brand": " "}, {"brand": "x" * 129},
    {"address": " "}, {"address": "x" * 1001}, {"fuel_type_ids": []},
    {"fuel_type_ids": [PETROL, PETROL]}, {"fuel_type_ids": ["bad-uuid"]},
    {"verification_status": "VERIFIED"}, {"is_verified": True}, {"source": "OSM"},
    {"created_by": str(uuid.uuid4())}, {"user_id": str(uuid.uuid4())}, {"role": "ADMIN"},
])
def test_creation_schema_rejects_invalid_and_privileged_fields(changes):
    with pytest.raises(ValidationError):
        StationCreate(**payload(**changes))


def test_station_policy_is_separate_and_configuration_is_validated():
    policy = Settings(_env_file=None, STATION_MAX_EFFECTIVE_DISTANCE_M=77)
    assert policy.POSSIBLE_DISTANCE_M == 150
    assert policy.VERIFIED_DISTANCE_M == 50
    assert policy.MAX_ACCEPTABLE_GPS_ACCURACY_M == 35
    assert policy.DUPLICATE_REPORT_WINDOW_MINUTES == 5
    assert policy.STATION_MAX_EFFECTIVE_DISTANCE_M == 77
    for values in [{"STATION_DUPLICATE_STRONG_M": 101}, {"STATION_MAX_GPS_ACCURACY_M": 0},
                   {"STATION_SCOPE_NORTH": 15.5}, {"STATION_SCOPE_EAST": 72.0}]:
        with pytest.raises(ValidationError):
            Settings(_env_file=None, **values)
    assert normalized("  ＴＥＳＴ—Oil ") == normalized("test oil")


@pytest.fixture
async def station_api(monkeypatch):
    url = os.getenv("TEST_DATABASE_URL")
    if not url:
        pytest.skip("Set TEST_DATABASE_URL to an isolated, migrated PostGIS test database")
    assert "test" in make_url(url).database, "Never run contribution fixtures on a development database"
    engine = create_async_engine(url)
    sessions = async_sessionmaker(engine, expire_on_commit=False)
    subject = uuid.uuid4()
    secret = "phase6-only-synthetic-jwt-test-secret"
    monkeypatch.setattr(settings, "SUPABASE_URL", "https://phase6.supabase.co")
    monkeypatch.setattr(settings, "SUPABASE_JWT_ALGORITHM", "HS256")
    monkeypatch.setattr(settings, "SUPABASE_JWT_SECRET", secret)
    claims = dict(sub=str(subject), email=f"{subject}@phase6-tests.invalid", role="authenticated",
                  iss="https://phase6.supabase.co/auth/v1", aud="authenticated",
                  exp=datetime.now(timezone.utc) + timedelta(minutes=5),
                  user_metadata={"role": "ADMIN"})
    headers = {"Authorization": "Bearer " + jwt.encode(claims, secret, algorithm="HS256")}

    async def db_override():
        async with sessions() as session:
            yield session

    old = dict(app.dependency_overrides)
    app.dependency_overrides[get_db] = db_override
    try:
        async with AsyncClient(transport=ASGITransport(app=app, raise_app_exceptions=False), base_url="http://test") as client:
            yield client, headers, engine, sessions, subject, claims, secret
    finally:
        app.dependency_overrides.clear()
        app.dependency_overrides.update(old)
        async with engine.begin() as connection:
            await connection.execute(text("""DELETE FROM fuel_stations WHERE created_by IN
                (SELECT id FROM users WHERE supabase_user_id=:subject)"""), {"subject": subject})
            await connection.execute(text("DELETE FROM users WHERE supabase_user_id=:subject"), {"subject": subject})
        await engine.dispose()


async def test_public_catalog_uses_active_database_rows_and_policy(station_api):
    client, _, engine, *_ = station_api
    inactive = uuid.uuid4()
    async with engine.begin() as db:
        await db.execute(text("""INSERT INTO fuel_types(id, code, name, category, is_active)
            VALUES (:id, :code, 'Inactive test fuel', 'ALTERNATIVE', false)"""),
            {"id": inactive, "code": f"TEST_{str(inactive)[:20]}"})
    try:
        response = await client.get("/api/v1/fuel-types")
        assert response.status_code == 200, response.text
        data = response.json()
        fuels = data["fuel_types"]
        assert any(f["id"] == PETROL and f["code"] == "PETROL" for f in fuels)
        assert str(inactive) not in {f["id"] for f in fuels}
        assert [f["display_order"] for f in fuels] == sorted(f["display_order"] for f in fuels)
        assert next(f for f in fuels if f["code"] == "EV_FAST_DC")["metadata"]["max_kw"] == 60
        assert data["station_creation_policy"]["max_gps_accuracy_m"] == 35
    finally:
        async with engine.begin() as db:
            await db.execute(text("DELETE FROM fuel_types WHERE id=:id"), {"id": inactive})


async def test_authenticated_creation_ownership_fuels_and_nearby_unknown(station_api):
    client, headers, engine, sessions, subject, *_ = station_api
    response = await client.post("/api/v1/stations", headers=headers, json=payload())
    assert response.status_code == 201, response.text
    station = response.json()
    assert station["verification_status"] == "COMMUNITY_ADDED"
    assert station["is_verified"] is False and station["source"] == "COMMUNITY"
    assert station["created_at"] and station["updated_at"]
    assert len(station["fuel_types"]) == 2
    async with sessions() as db:
        owner = await db.scalar(select(User).where(User.supabase_user_id == subject))
        assert station["created_by"] == str(owner.id) != str(subject)
        assert owner.role == "USER"
        stored = await db.get(FuelStation, uuid.UUID(station["id"]))
        assert stored.created_by == owner.id
        offerings = (await db.scalars(select(StationFuelType.fuel_type_id).where(
            StationFuelType.station_id == stored.id))).all()
        assert set(map(str, offerings)) == {PETROL, DIESEL}
        assert await db.scalar(text("SELECT count(*) FROM availability_reports WHERE station_id=:id"), {"id": stored.id}) == 0
    nearby = await client.get("/api/v1/stations/nearby", params=dict(latitude=LAT, longitude=LON, radius_m=200))
    found = next(s for s in nearby.json()["stations"] if s["id"] == station["id"])
    assert found["source"] == "COMMUNITY" and found["verification_status"] == "COMMUNITY_ADDED"
    assert found["distance_m"] < 1
    for fuel in found["fuel_types"]:
        assert fuel["availability_status"] == "UNKNOWN"
        assert fuel["freshness"] is None and fuel["reported_at"] is None


@pytest.mark.parametrize("auth", ["guest", "invalid", "expired"])
async def test_guests_invalid_and_expired_tokens_cannot_create(station_api, auth):
    client, _, _, _, _, claims, secret = station_api
    headers = {} if auth == "guest" else {"Authorization": "Bearer invalid"}
    if auth == "expired":
        headers = {"Authorization": "Bearer " + jwt.encode({**claims, "exp": datetime.now(timezone.utc) - timedelta(minutes=5)}, secret, algorithm="HS256")}
    response = await client.post("/api/v1/stations", headers=headers, json=payload())
    assert response.status_code == 401 and response.headers["www-authenticate"] == "Bearer"


@pytest.mark.parametrize("changes", [
    {"latitude": 90.1}, {"longitude": -180.1}, {"reporter_latitude": 100},
    {"gps_accuracy_meters": -1}, {"gps_accuracy_meters": 0}, {"gps_accuracy_meters": 35.1},
    {"reporter_latitude": LAT - .01}, {"latitude": 24.3, "reporter_latitude": 24.3},
    {"fuel_type_ids": [str(uuid.uuid4())]}, {"fuel_type_ids": []},
    {"fuel_type_ids": [PETROL, PETROL]}, {"name": " "}, {"brand": ""}, {"address": ""},
    {"verification_status": "VERIFIED"}, {"created_by": str(uuid.uuid4())},
])
async def test_invalid_create_requests_are_rejected_without_station_rows(station_api, changes):
    client, headers, engine, *_ = station_api
    async with engine.connect() as db:
        before = await db.scalar(text("SELECT count(*) FROM fuel_stations"))
    response = await client.post("/api/v1/stations", headers=headers, json=payload(**changes))
    assert response.status_code == 422, response.text
    async with engine.connect() as db:
        assert await db.scalar(text("SELECT count(*) FROM fuel_stations")) == before


async def test_missing_required_information_and_inactive_fuel(station_api):
    client, headers, engine, *_ = station_api
    for field in ["name", "brand", "address", "latitude", "reporter_longitude", "gps_accuracy_meters", "fuel_type_ids"]:
        body = payload()
        del body[field]
        assert (await client.post("/api/v1/stations", headers=headers, json=body)).status_code == 422
    inactive = uuid.uuid4()
    async with engine.begin() as db:
        await db.execute(text("""INSERT INTO fuel_types (id,code,name,category,is_active)
            VALUES (:id,:code,'Inactive','GAS',false)"""), {"id": inactive, "code": str(inactive)[:30]})
    try:
        response = await client.post("/api/v1/stations", headers=headers, json=payload(fuel_type_ids=[str(inactive)]))
        assert response.status_code == 422
    finally:
        async with engine.begin() as db:
            await db.execute(text("DELETE FROM fuel_types WHERE id=:id"), {"id": inactive})


async def test_duplicate_review_and_distinct_confirmation_are_enforced_on_post(station_api):
    client, headers, *_ = station_api
    first = await client.post("/api/v1/stations", headers=headers, json=payload())
    assert first.status_code == 201, first.text
    station_id = first.json()["id"]
    # Public review endpoint and POST both use the same PostGIS/name/brand signals.
    duplicate = await client.get("/api/v1/stations/duplicates", params=dict(
        latitude=LAT, longitude=LON, name="COMMUNITY-test station", brand="test operator"))
    candidate = duplicate.json()["candidates"][0]
    assert candidate["blocks_creation"] is True and candidate["strength"] == "STRONG"
    assert candidate["distance_m"] < 1
    obvious = await client.post("/api/v1/stations", headers=headers, json=payload(confirmed_distinct_station_ids=[station_id]))
    assert obvious.status_code == 409, obvious.text
    assert obvious.json()["detail"]["candidates"][0]["blocks_creation"] is True
    different = payload(name="Distinct opposite-side station", brand="Different brand", longitude=LON + .0004)
    review = await client.post("/api/v1/stations", headers=headers, json=different)
    assert review.status_code == 409, review.text
    candidate = review.json()["detail"]["candidates"][0]
    assert candidate["strength"] == "POSSIBLE" and not candidate["blocks_creation"]
    assert 30 < candidate["distance_m"] < 100
    # Arbitrary acknowledgement UUID does not bypass the real candidates.
    wrong = await client.post("/api/v1/stations", headers=headers, json={**different, "confirmed_distinct_station_ids": [str(uuid.uuid4())]})
    assert wrong.status_code == 409
    allowed = await client.post("/api/v1/stations", headers=headers, json={**different, "confirmed_distinct_station_ids": [station_id]})
    assert allowed.status_code == 201, allowed.text
    assert allowed.json()["is_verified"] is False


@pytest.mark.parametrize("distance, strength", [(29, "STRONG"), (31, "POSSIBLE"), (99, "POSSIBLE"), (101, None)])
async def test_postgis_duplicate_distance_bands(station_api, distance, strength):
    client, headers, engine, *_ = station_api
    response = await client.post("/api/v1/stations", headers=headers, json=payload())
    assert response.status_code == 201, response.text
    async with engine.connect() as db:
        row = (await db.execute(text("""SELECT ST_Y(p::geometry) AS lat, ST_X(p::geometry) AS lon
            FROM (SELECT ST_Project(ST_SetSRID(ST_MakePoint(:lon,:lat),4326)::geography,CAST(:distance AS double precision),CAST(0 AS double precision)) AS p) q"""),
            {"lon": LON, "lat": LAT, "distance": distance})).one()
    result = await client.get("/api/v1/stations/duplicates", params=dict(latitude=row.lat, longitude=row.lon, name="Other", brand="Other"))
    assert result.status_code == 200, result.text
    candidates = result.json()["candidates"]
    if strength is None:
        assert candidates == []
    else:
        assert len(candidates) == 1 and candidates[0]["strength"] == strength
        assert not candidates[0]["blocks_creation"]  # Distance alone is not identity.


@pytest.mark.parametrize("raw_distance, expected", [(184, 201), (186, 422)])
async def test_postgis_effective_distance_accounts_for_gps_accuracy(station_api, raw_distance, expected):
    client, headers, engine, *_ = station_api
    async with engine.connect() as db:
        row = (await db.execute(text("""SELECT ST_Y(p::geometry) AS lat, ST_X(p::geometry) AS lon
            FROM (SELECT ST_Project(ST_SetSRID(ST_MakePoint(:lon,:lat),4326)::geography,CAST(:distance AS double precision),CAST(0 AS double precision)) AS p) q"""),
            {"lon": LON, "lat": LAT, "distance": raw_distance})).one()
    response = await client.post("/api/v1/stations", headers=headers, json=payload(
        reporter_latitude=row.lat, reporter_longitude=row.lon, gps_accuracy_meters=35))
    assert response.status_code == expected, response.text


async def test_real_foreign_key_failure_rolls_back_station_and_offerings(station_api, monkeypatch):
    client, headers, engine, *_ = station_api
    # Force a relationship insert failure AFTER normal catalog validation. The real
    # PostgreSQL FK rejects this; the previously flushed station must roll back too.
    monkeypatch.setattr("app.api.v1.endpoints.stations.StationFuelType",
                        lambda **kwargs: StationFuelType(fuel_type_id=uuid.uuid4()))
    response = await client.post("/api/v1/stations", headers=headers, json=payload())
    assert response.status_code == 500
    async with engine.connect() as db:
        assert await db.scalar(text("SELECT count(*) FROM fuel_stations WHERE name='Community Test Station'")) == 0
        assert await db.scalar(text("""SELECT count(*) FROM station_fuel_types s
            LEFT JOIN fuel_stations f ON f.id=s.station_id WHERE f.id IS NULL""")) == 0
