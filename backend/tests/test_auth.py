"""Targeted Phase 5 checks; synthetic signing keys, no Supabase or PostGIS needed."""

import time
import uuid
from datetime import datetime, timezone
from types import SimpleNamespace
from unittest.mock import AsyncMock, Mock

import httpx
import pytest
from cryptography.hazmat.primitives.asymmetric import ec, rsa
from cryptography.hazmat.primitives import serialization
from fastapi import HTTPException
from jose import jwk, jwt
from sqlalchemy.exc import IntegrityError

from app.api.deps import get_current_user, get_db
from app.core.auth import SigningKeys, validate_access_token
from app.core.config import settings
from app.main import app
from app.models.user import User
from app.models.availability_report import AvailabilityReport
from app.services.profiles import resolve_profile

SUBJECT = uuid.UUID("b0000000-0000-4000-8000-000000000001")
SECRET = "synthetic-unit-test-secret-" + "x" * 40


def claims(**overrides):
    return dict(sub=str(SUBJECT), email="person@example.test", role="authenticated",
                iss="https://phase5.supabase.co/auth/v1", aud="authenticated",
                exp=int(time.time()) + 300, **overrides)


@pytest.fixture(autouse=True)
def configure_auth(monkeypatch):
    monkeypatch.setattr(settings, "SUPABASE_URL", "https://phase5.supabase.co")
    monkeypatch.setattr(settings, "SUPABASE_JWT_ALGORITHM", "HS256")
    monkeypatch.setattr(settings, "SUPABASE_JWT_SECRET", SECRET)


async def test_valid_legacy_token():
    result = await validate_access_token(jwt.encode(claims(), SECRET, algorithm="HS256"))
    assert result["sub"] == str(SUBJECT)


@pytest.mark.parametrize("changes", [
    {"exp": 1}, {"iss": "https://other.supabase.co/auth/v1"}, {"aud": "other"},
    {"sub": "not-a-uuid"}, {"role": "service_role"}, {"role": "anon"},
    {"is_anonymous": True}, {"email": ""},
])
async def test_invalid_claims_rejected(changes):
    payload = claims()
    payload.update(changes)
    with pytest.raises(HTTPException) as error:
        await validate_access_token(jwt.encode(payload, SECRET, algorithm="HS256"))
    assert error.value.status_code == 401


@pytest.mark.parametrize("field", ["exp", "iss", "aud", "sub"])
async def test_required_claims(field):
    payload = claims()
    payload.pop(field)
    with pytest.raises(HTTPException) as error:
        await validate_access_token(jwt.encode(payload, SECRET, algorithm="HS256"))
    assert error.value.status_code == 401


async def test_wrong_signature_and_malformed_tokens():
    for token in ["broken", jwt.encode(claims(), "another-secret", algorithm="HS256")]:
        with pytest.raises(HTTPException) as error:
            await validate_access_token(token)
        assert error.value.status_code == 401


async def test_unconfigured_auth_fails_closed(monkeypatch):
    monkeypatch.setattr(settings, "SUPABASE_URL", "")
    with pytest.raises(HTTPException) as error:
        await validate_access_token(jwt.encode(claims(), SECRET, algorithm="HS256"))
    assert error.value.status_code == 503


@pytest.mark.parametrize("algorithm", ["ES256", "RS256"])
async def test_asymmetric_signatures_and_algorithm_pinning(monkeypatch, algorithm):
    private = ec.generate_private_key(ec.SECP256R1()) if algorithm == "ES256" else rsa.generate_private_key(65537, 2048)
    pem = private.private_bytes(serialization.Encoding.PEM, serialization.PrivateFormat.PKCS8,
                               serialization.NoEncryption())
    public = private.public_key().public_bytes(serialization.Encoding.PEM,
                                              serialization.PublicFormat.SubjectPublicKeyInfo)
    public_jwk = jwk.construct(public, algorithm).to_dict()
    public_jwk.update(kid="test-key", alg=algorithm)
    cache = SigningKeys()
    cache.keys, cache.url, cache.fetched_at = [public_jwk], "https://phase5.supabase.co/auth/v1", time.monotonic()
    monkeypatch.setattr("app.core.auth.signing_keys", cache)
    monkeypatch.setattr(settings, "SUPABASE_JWT_ALGORITHM", algorithm)
    token = jwt.encode(claims(), pem, algorithm=algorithm, headers={"kid": "test-key"})
    assert (await validate_access_token(token))["sub"] == str(SUBJECT)
    with pytest.raises(HTTPException) as error:
        await validate_access_token(jwt.encode(claims(), SECRET, algorithm="HS256"))
    assert error.value.status_code == 401
    with pytest.raises(HTTPException):
        await validate_access_token(jwt.encode(claims(), pem, algorithm=algorithm, headers={"kid": "unknown"}))


async def test_jwks_fetch_cache_rotation_and_outage(monkeypatch):
    key = {"kid": "rotated", "alg": "ES256", "kty": "EC"}
    requests = []

    async def get(self, url):
        requests.append(url)
        return httpx.Response(200, json={"keys": [key]}, request=httpx.Request("GET", url))

    monkeypatch.setattr(httpx.AsyncClient, "get", get)
    cache = SigningKeys()
    issuer = "https://phase5.supabase.co/auth/v1"
    assert await cache.get(issuer, "rotated", "ES256") == key
    assert await cache.get(issuer, "rotated", "ES256") == key
    assert len(requests) == 1
    cache.fetched_at -= 31
    with pytest.raises(HTTPException) as error:
        await cache.get(issuer, "missing", "ES256")
    assert error.value.status_code == 401 and len(requests) == 2
    cache.fetched_at -= 601

    async def unavailable(self, url):
        raise httpx.ConnectError("offline")

    monkeypatch.setattr(httpx.AsyncClient, "get", unavailable)
    with pytest.raises(HTTPException) as error:
        await cache.get(issuer, "rotated", "ES256")
    assert error.value.status_code == 503


async def test_profile_create_and_repeat_preserve_role_and_display_name():
    user = SimpleNamespace(id=uuid.uuid4(), supabase_user_id=SUBJECT,
                           email="person@example.test", name="Edited", role="USER")
    db = AsyncMock()
    db.scalar.side_effect = [None, user]
    assert await resolve_profile(db, claims(user_metadata={"display_name": "Initial", "role": "ADMIN"})) is user
    statement = db.execute.call_args.args[0]
    values = statement.compile().params
    assert values["supabase_user_id"] == SUBJECT and values["role"] == "USER"
    assert "ON CONFLICT (supabase_user_id) DO NOTHING" in str(statement)
    db.reset_mock()
    db.scalar.side_effect = None
    db.scalar.return_value = user
    assert await resolve_profile(db, claims(user_metadata={"display_name": "Changed", "role": "ADMIN"})) is user
    db.execute.assert_not_called()
    assert user.name == "Edited" and user.role == "USER"


async def test_profile_email_conflict_does_not_link_accounts():
    db = AsyncMock()
    db.scalar.return_value = None
    db.execute.side_effect = IntegrityError("insert", {}, Exception("unique email"))
    with pytest.raises(HTTPException) as error:
        await resolve_profile(db, claims())
    assert error.value.status_code == 409
    db.rollback.assert_awaited_once()


async def test_concurrent_profile_email_conflict_reuses_only_same_subject_winner():
    user = SimpleNamespace(id=uuid.uuid4(), supabase_user_id=SUBJECT,
                           email='person@example.test', name='Preserved', role='USER')
    db = AsyncMock()
    db.scalar.side_effect = [None, user]
    db.execute.side_effect = IntegrityError('insert', {}, Exception('concurrent email index'))
    assert await resolve_profile(db, claims()) is user
    db.rollback.assert_awaited_once()
    assert user.name == 'Preserved'


async def test_profile_email_update_conflict_does_not_silently_succeed():
    user = SimpleNamespace(id=uuid.uuid4(), supabase_user_id=SUBJECT,
                           email='old@example.test', name='Preserved', role='USER')
    # After rollback PostgreSQL restores the old email, so a failed update must
    # still return 409 instead of reporting the requested new email as saved.
    db = AsyncMock()
    db.scalar.return_value = user
    db.commit.side_effect = IntegrityError('update', {}, Exception('email taken'))
    async def restore_old_email():
        user.email = 'old@example.test'
    db.rollback.side_effect = restore_old_email
    with pytest.raises(HTTPException) as error:
        await resolve_profile(db, claims())
    assert error.value.status_code == 409


async def test_protected_routes_and_public_evidence_policy():
    db = AsyncMock()
    db.execute.return_value.all = lambda: []
    old = dict(app.dependency_overrides)
    app.dependency_overrides[get_db] = lambda: db
    try:
        async with httpx.AsyncClient(transport=httpx.ASGITransport(app=app), base_url="http://test") as client:
            for method, path, kwargs in [
                ("GET", "/api/v1/users/me", {}),
                ("PATCH", "/api/v1/users/me", {"json": {"display_name": "Name"}}),
                ("POST", "/api/v1/reports/availability", {"json": {}}),
                ("POST", f"/api/v1/reports/{uuid.uuid4()}/images", {"files": {"image_file": ("a.png", b"bad", "image/png")}}),
            ]:
                response = await client.request(method, path, **kwargs)
                assert response.status_code == 401, response.text
                assert response.headers["www-authenticate"] == "Bearer"
            response = await client.get("/api/v1/users/me", headers={"Authorization": "Bearer invalid"})
            assert response.status_code == 401
            response = await client.get(f"/api/v1/stations/{uuid.uuid4()}/images")
            assert response.status_code == 200
            assert (await client.get("/api/v1/health?check_db=false")).status_code == 200
        db.commit.assert_not_awaited()
    finally:
        app.dependency_overrides.clear()
        app.dependency_overrides.update(old)


async def test_profile_api_uses_verified_identity_and_permits_only_name(monkeypatch):
    user = User(id=uuid.uuid4(), supabase_user_id=SUBJECT, email="person@example.test",
                name="Initial", role="USER", created_at=datetime.now(timezone.utc))
    resolver = AsyncMock(return_value=user)
    monkeypatch.setattr("app.api.deps.resolve_profile", resolver)
    db = AsyncMock()
    old = dict(app.dependency_overrides)
    app.dependency_overrides[get_db] = lambda: db
    headers = {"Authorization": "Bearer " + jwt.encode(claims(), SECRET, algorithm="HS256")}
    try:
        async with httpx.AsyncClient(transport=httpx.ASGITransport(app=app), base_url="http://test") as client:
            response = await client.get("/api/v1/users/me", headers=headers)
            assert response.status_code == 200 and response.json()["display_name"] == "Initial"
            assert resolver.call_args.args[1]["sub"] == str(SUBJECT)
            response = await client.patch("/api/v1/users/me", headers=headers, json={"display_name": " Updated "})
            assert response.status_code == 200 and user.name == "Updated"
            for body in [{"display_name": " "}, {"display_name": "x", "role": "ADMIN"}, {"email": "other@test"}]:
                assert (await client.patch("/api/v1/users/me", headers=headers, json=body)).status_code == 422
    finally:
        app.dependency_overrides.clear()
        app.dependency_overrides.update(old)


async def test_report_uses_authenticated_user_and_ignores_spoofed_owner(monkeypatch):
    owner_id = uuid.uuid4()
    station_id, fuel_id = uuid.uuid4(), uuid.uuid4()
    user = SimpleNamespace(id=owner_id)
    monkeypatch.setattr("app.api.deps.resolve_profile", AsyncMock(return_value=user))
    db = AsyncMock()
    db.get.side_effect = [SimpleNamespace(id=station_id), SimpleNamespace(is_active=True, name="Petrol"),
                          SimpleNamespace(fuel_status="AVAILABLE", freshness="FRESH", reported_at=datetime.now(timezone.utc))]
    db.scalar.side_effect = [station_id, 20.0, None]
    db.add = Mock()

    async def refresh(report):
        report.id = uuid.uuid4()
        report.created_at = datetime.now(timezone.utc)

    db.refresh.side_effect = refresh
    old = dict(app.dependency_overrides)
    app.dependency_overrides[get_db] = lambda: db
    try:
        async with httpx.AsyncClient(transport=httpx.ASGITransport(app=app), base_url="http://test") as client:
            response = await client.post("/api/v1/reports/availability",
                headers={"Authorization": "Bearer " + jwt.encode(claims(), SECRET, algorithm="HS256")},
                json={"station_id": str(station_id), "fuel_type_id": str(fuel_id),
                      "availability_status": "AVAILABLE", "latitude": 19.033, "longitude": 73.016,
                      "gps_accuracy_meters": 5, "user_id": str(uuid.uuid4())})
        assert response.status_code == 201, response.text
        report = db.add.call_args.args[0]
        assert isinstance(report, AvailabilityReport) and report.user_id == owner_id
        assert report.verification_status == "VERIFIED"
        duplicate_params = db.scalar.call_args.args[0].compile().params
        assert owner_id in duplicate_params.values()
    finally:
        app.dependency_overrides.clear()
        app.dependency_overrides.update(old)
