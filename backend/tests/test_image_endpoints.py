"""Image endpoint tests with isolated temporary storage and a fake DB session."""

from datetime import datetime, timezone
from io import BytesIO
from types import SimpleNamespace
from unittest.mock import AsyncMock
import os
import uuid

from httpx import ASGITransport, AsyncClient
from fastapi import Depends
from PIL import Image
import pytest
from sqlalchemy import text
from sqlalchemy.ext.asyncio import async_sessionmaker, create_async_engine

from app.api.deps import get_current_user, get_db
from app.api.v1.endpoints.images import get_image_storage
from app.core.config import settings
from app.main import app
from app.models.image import Image as ImageModel
from app.services.image_storage import FilesystemImageStorage
from app.services.profiles import resolve_profile


STATION_ID = uuid.UUID("10000000-0000-0000-0000-000000000001")
REPORT_ID = uuid.UUID("20000000-0000-0000-0000-000000000001")
FUEL_TYPE_ID = uuid.UUID("00000000-0000-0000-0000-000000000001")
TEST_USER_ID = uuid.UUID("30000000-0000-4000-8000-000000000001")


def _png() -> bytes:
    output = BytesIO()
    Image.new("RGB", (16, 12), color=(220, 80, 30)).save(output, format="PNG")
    return output.getvalue()


class _Result:
    def __init__(self, report_row=None, rows=None):
        self.report_row = report_row
        self.rows = rows or []

    def one_or_none(self):
        return self.report_row

    def all(self):
        return self.rows


class _FakeDatabase:
    def __init__(self, *, report=True, existing_image=None, fail_commit=False):
        self.report = (
            SimpleNamespace(
                id=REPORT_ID,
                station_id=STATION_ID,
                user_id=TEST_USER_ID,
                report_location=object(),
                gps_accuracy_meters=6.5,
                reported_at=datetime.now(timezone.utc),
            )
            if report
            else None
        )
        self.existing_image = existing_image
        self.fail_commit = fail_commit
        self.added = None
        self.rollback_count = 0
        self.image_for_get = None
        self.evidence_rows = []

    async def execute(self, statement):
        query = str(statement)
        if "ST_X" in query and "FROM images" not in query:
            return _Result((self.report, 73.01625, 19.03305) if self.report else None)
        return _Result(rows=self.evidence_rows)

    async def scalar(self, statement):
        if "availability_reports" in str(statement):
            return REPORT_ID
        return self.existing_image

    async def get(self, model, key):
        if model is ImageModel and self.image_for_get and self.image_for_get.id == key:
            return self.image_for_get
        return None

    def add(self, value):
        self.added = value

    async def commit(self):
        if self.fail_commit:
            raise RuntimeError("simulated database failure")

    async def refresh(self, value):
        value.uploaded_at = datetime.now(timezone.utc)

    async def rollback(self):
        self.rollback_count += 1


@pytest.fixture
def isolated_api(tmp_path):
    database = _FakeDatabase()
    storage = FilesystemImageStorage(tmp_path / "uploads")
    old_overrides = dict(app.dependency_overrides)

    async def override_db():
        yield database

    app.dependency_overrides[get_db] = override_db
    app.dependency_overrides[get_current_user] = lambda: SimpleNamespace(id=TEST_USER_ID)
    app.dependency_overrides[get_image_storage] = lambda: storage
    try:
        yield database, storage
    finally:
        app.dependency_overrides.clear()
        app.dependency_overrides.update(old_overrides)


@pytest.mark.asyncio
async def test_upload_persists_report_association_and_returns_retrieval_url(isolated_api):
    database, storage = isolated_api
    async with AsyncClient(transport=ASGITransport(app=app), base_url="http://test") as client:
        response = await client.post(
            f"/api/v1/reports/{REPORT_ID}/images",
            files={"image_file": ("private-device-name.png", _png(), "text/plain")},
        )

    assert response.status_code == 201, response.text
    body = response.json()
    assert body["report_id"] == str(REPORT_ID)
    assert body["station_id"] == str(STATION_ID)
    assert body["mime_type"] == "image/png"
    assert body["image_url"] == f"/api/v1/images/{body['id']}"
    assert database.added.report_id == REPORT_ID
    assert database.added.station_id == STATION_ID
    assert database.added.user_id == TEST_USER_ID
    assert database.added.capture_location.desc == "POINT(73.01625 19.03305)"
    assert database.added.gps_accuracy_meters == 6.5
    assert list(storage.directory.iterdir())


@pytest.mark.asyncio
async def test_unknown_report_is_rejected_without_storing_file(isolated_api):
    database, storage = isolated_api
    database.report = None
    async with AsyncClient(transport=ASGITransport(app=app), base_url="http://test") as client:
        response = await client.post(
            f"/api/v1/reports/{REPORT_ID}/images",
            files={"image_file": ("evidence.png", _png(), "image/png")},
        )
    assert response.status_code == 404
    assert not storage.directory.exists()


@pytest.mark.asyncio
async def test_owner_retry_returns_existing_image(isolated_api):
    database, storage = isolated_api
    existing_id = uuid.uuid4()
    database.existing_image = existing_id
    database.image_for_get = SimpleNamespace(
        id=existing_id,
        report_id=REPORT_ID,
        station_id=STATION_ID,
        mime_type="image/jpeg",
        file_size_bytes=512,
        uploaded_at=datetime.now(timezone.utc),
    )
    async with AsyncClient(transport=ASGITransport(app=app), base_url="http://test") as client:
        response = await client.post(
            f"/api/v1/reports/{REPORT_ID}/images",
            files={"image_file": ("evidence.png", _png(), "image/png")},
        )
    assert response.status_code == 200
    assert response.json()["id"] == str(existing_id)
    assert database.added is None
    assert not storage.directory.exists()


@pytest.mark.asyncio
@pytest.mark.parametrize('already_uploaded', [False, True])
async def test_other_user_cannot_upload_or_use_existing_image_retry(isolated_api, already_uploaded):
    database, storage = isolated_api
    database.report.user_id = uuid.uuid4()
    if already_uploaded:
        database.existing_image = uuid.uuid4()
    database.scalar = AsyncMock(return_value=database.existing_image)
    async with AsyncClient(transport=ASGITransport(app=app), base_url='http://test') as client:
        response = await client.post(
            f'/api/v1/reports/{REPORT_ID}/images',
            files={'image_file': ('evidence.png', _png(), 'image/png')},
        )
    assert response.status_code == 403
    database.scalar.assert_not_awaited()
    assert database.added is None
    assert not storage.directory.exists()


@pytest.mark.asyncio
async def test_malformed_image_and_oversized_upload_are_rejected(isolated_api, monkeypatch):
    _, storage = isolated_api
    async with AsyncClient(transport=ASGITransport(app=app), base_url="http://test") as client:
        malformed = await client.post(
            f"/api/v1/reports/{REPORT_ID}/images",
            files={"image_file": ("fake.png", b"not a png", "image/png")},
        )
        monkeypatch.setattr(settings, "IMAGE_MAX_FILE_SIZE_BYTES", 10)
        oversized = await client.post(
            f"/api/v1/reports/{REPORT_ID}/images",
            files={"image_file": ("large.png", _png(), "image/png")},
        )
    assert malformed.status_code == 422
    assert oversized.status_code == 413
    assert not storage.directory.exists()


@pytest.mark.asyncio
async def test_database_failure_removes_newly_stored_file(isolated_api):
    database, storage = isolated_api
    database.fail_commit = True
    transport = ASGITransport(app=app, raise_app_exceptions=False)
    async with AsyncClient(transport=transport, base_url="http://test") as client:
        response = await client.post(
            f"/api/v1/reports/{REPORT_ID}/images",
            files={"image_file": ("evidence.png", _png(), "image/png")},
        )
    assert response.status_code == 500
    assert database.rollback_count == 1
    assert list(storage.directory.iterdir()) == []


@pytest.mark.asyncio
async def test_image_download_serves_stored_bytes(isolated_api):
    database, storage = isolated_api
    sanitized = _png()
    key = storage.save(sanitized, "png")
    image = SimpleNamespace(
        id=uuid.uuid4(), storage_path=key, mime_type="image/png", report_id=REPORT_ID, station_id=STATION_ID,
    )
    database.image_for_get = image
    async with AsyncClient(transport=ASGITransport(app=app), base_url="http://test") as client:
        response = await client.get(f"/api/v1/images/{image.id}")
    assert response.status_code == 200
    assert response.headers["content-type"] == "image/png"
    assert response.content == sanitized


@pytest.mark.asyncio
async def test_station_evidence_response_uses_linked_report_metadata(isolated_api):
    database, _ = isolated_api
    reported_at = datetime.now(timezone.utc)
    image = SimpleNamespace(
        id=uuid.uuid4(),
        report_id=REPORT_ID,
        station_id=STATION_ID,
        mime_type="image/png",
        file_size_bytes=120,
        uploaded_at=reported_at,
    )
    database.evidence_rows = [
        (image, reported_at, "VERIFIED", "AVAILABLE", "Petrol")
    ]
    async with AsyncClient(transport=ASGITransport(app=app), base_url="http://test") as client:
        response = await client.get(f"/api/v1/stations/{STATION_ID}/images")

    assert response.status_code == 200
    assert len(response.json()) == 1
    assert response.json()[0]["report_id"] == str(REPORT_ID)
    assert response.json()[0]["fuel_type_name"] == "Petrol"
    assert response.json()[0]["availability_status"] == "AVAILABLE"
    assert response.json()[0]["freshness"] == "FRESH"


@pytest.mark.asyncio
async def test_postgis_image_report_round_trip_when_test_database_is_configured(tmp_path):
    """Optional real PostGIS check; fake-session tests above always run."""
    database_url = os.getenv("TEST_DATABASE_URL")
    if not database_url:
        pytest.skip("Set TEST_DATABASE_URL to a disposable initialized PostgreSQL/PostGIS database")

    engine = create_async_engine(database_url)
    sessions = async_sessionmaker(engine, expire_on_commit=False)
    storage = FilesystemImageStorage(tmp_path / "uploads")
    old_overrides = dict(app.dependency_overrides)
    station_id = uuid.uuid4()
    subject = uuid.uuid4()

    async def override_db():
        async with sessions() as session:
            yield session

    async def authenticated_test_user(db=Depends(get_db)):
        return await resolve_profile(db, {"sub": str(subject), "email": f"{subject}@tests.invalid"})

    app.dependency_overrides[get_db] = override_db
    app.dependency_overrides[get_current_user] = authenticated_test_user
    app.dependency_overrides[get_image_storage] = lambda: storage
    try:
        async with engine.begin() as connection:
            await connection.execute(
                text("""INSERT INTO fuel_stations
                    (id, name, operator, address, location, verification_status)
                    VALUES (:id, 'Image Test Station', 'Test', 'Test address',
                    ST_SetSRID(ST_MakePoint(73.01625, 19.03305), 4326)::geography, 'VERIFIED')"""),
                {"id": station_id},
            )
            await connection.execute(
                text("""INSERT INTO station_fuel_types (station_id, fuel_type_id)
                    VALUES (:station_id, :fuel_id)"""),
                {"station_id": station_id, "fuel_id": FUEL_TYPE_ID},
            )

        async with AsyncClient(transport=ASGITransport(app=app), base_url="http://test") as client:
            report_response = await client.post(
                "/api/v1/reports/availability",
                json={
                    "station_id": str(station_id),
                    "fuel_type_id": str(FUEL_TYPE_ID),
                    "availability_status": "AVAILABLE",
                    "latitude": 19.03305,
                    "longitude": 73.01625,
                    "gps_accuracy_meters": 5,
                },
            )
            assert report_response.status_code == 201, report_response.text
            report_id = report_response.json()["id"]
            owner_subject = subject
            subject = uuid.uuid4()
            denied = await client.post(
                f"/api/v1/reports/{report_id}/images",
                files={"image_file": ("evidence.png", _png(), "image/png")},
            )
            assert denied.status_code == 403, denied.text
            subject = owner_subject
            upload_response = await client.post(
                f"/api/v1/reports/{report_id}/images",
                files={"image_file": ("evidence.png", _png(), "image/png")},
            )
            assert upload_response.status_code == 201, upload_response.text
            retry = await client.post(
                f"/api/v1/reports/{report_id}/images",
                files={"image_file": ("evidence.png", _png(), "image/png")},
            )
            assert retry.status_code == 200
            assert retry.json()['id'] == upload_response.json()['id']
            subject = uuid.uuid4()
            denied_retry = await client.post(
                f"/api/v1/reports/{report_id}/images",
                files={"image_file": ("evidence.png", _png(), "image/png")},
            )
            assert denied_retry.status_code == 403
            app.dependency_overrides.pop(get_current_user)
            unauthenticated = await client.post(
                f"/api/v1/reports/{report_id}/images",
                files={"image_file": ("evidence.png", _png(), "image/png")},
            )
            assert unauthenticated.status_code == 401
            images_response = await client.get(f"/api/v1/stations/{station_id}/images")
            assert images_response.status_code == 200, images_response.text
            evidence = images_response.json()
            assert len(evidence) == 1
            assert evidence[0]["report_id"] == report_id
            assert evidence[0]["availability_status"] == "AVAILABLE"
            image_response = await client.get(evidence[0]["image_url"])
            assert image_response.status_code == 200
            assert image_response.headers["content-type"] == "image/png"
    finally:
        async with engine.begin() as connection:
            await connection.execute(
                text("DELETE FROM images WHERE station_id = :id"), {"id": station_id}
            )
            await connection.execute(
                text("DELETE FROM fuel_stations WHERE id = :id"), {"id": station_id}
            )
        await engine.dispose()
        app.dependency_overrides.clear()
        app.dependency_overrides.update(old_overrides)
