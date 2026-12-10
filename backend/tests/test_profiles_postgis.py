"""Real PostgreSQL profile transactions; tokens here are synthetic, not Supabase."""

import asyncio
from datetime import datetime, timedelta, timezone
import os
import uuid

from fastapi import HTTPException
from httpx import ASGITransport, AsyncClient
from jose import jwt
import pytest
from sqlalchemy import select, text
from sqlalchemy.ext.asyncio import async_sessionmaker, create_async_engine
from sqlalchemy.engine import make_url

from app.api.deps import get_db
from app.core.config import settings
from app.main import app
from app.models.user import User
from app.services.profiles import resolve_profile


@pytest.fixture
async def profiles_db():
    url = os.getenv('TEST_DATABASE_URL')
    if not url:
        pytest.skip('Set TEST_DATABASE_URL to an isolated initialized PostGIS database')
    engine = create_async_engine(url)
    sessions = async_sessionmaker(engine, expire_on_commit=False)
    yield engine, sessions
    await engine.dispose()


async def test_concurrent_first_access_creates_one_profile_and_preserves_edits(profiles_db):
    engine, sessions = profiles_db
    subject = uuid.uuid4()
    claims = {'sub': str(subject), 'email': f'{subject}@tests.invalid',
              'user_metadata': {'display_name': 'Initial', 'role': 'ADMIN'}}

    async def first_access():
        async with sessions() as db:
            return (await resolve_profile(db, claims)).id

    try:
        ids = await asyncio.gather(*(first_access() for _ in range(8)))
        assert len(set(ids)) == 1
        assert ids[0] != subject
        async with sessions() as db:
            user = await db.get(User, ids[0])
            assert user.role == 'USER'
            user.name = 'Locally edited'
            await db.commit()
        assert await first_access() == ids[0]
        async with sessions() as db:
            rows = (await db.scalars(select(User).where(User.supabase_user_id == subject))).all()
            assert len(rows) == 1
            assert rows[0].name == 'Locally edited'
    finally:
        async with engine.begin() as db:
            await db.execute(text('DELETE FROM users WHERE supabase_user_id=:subject'), {'subject': subject})


async def test_profile_email_collision_cannot_claim_existing_identity(profiles_db):
    engine, sessions = profiles_db
    subject_a, subject_b = uuid.uuid4(), uuid.uuid4()
    email = f'{subject_a}@tests.invalid'
    try:
        async with sessions() as db:
            owner = await resolve_profile(db, {'sub': str(subject_a), 'email': email})
        async with sessions() as db:
            with pytest.raises(HTTPException) as error:
                await resolve_profile(db, {'sub': str(subject_b), 'email': email})
            assert error.value.status_code == 409
            existing = await db.scalar(select(User).where(User.email == email))
            assert existing.id == owner.id
            assert existing.supabase_user_id == subject_a
    finally:
        async with engine.begin() as db:
            await db.execute(text('DELETE FROM users WHERE supabase_user_id=:subject'), {'subject': subject_a})


async def test_verified_jwt_profile_api_uses_real_database(profiles_db, monkeypatch):
    engine, sessions = profiles_db
    subject = uuid.uuid4()
    secret = 'phase55-synthetic-token-test-secret-only'
    monkeypatch.setattr(settings, 'SUPABASE_URL', 'https://phase55.supabase.co')
    monkeypatch.setattr(settings, 'SUPABASE_JWT_ALGORITHM', 'HS256')
    monkeypatch.setattr(settings, 'SUPABASE_JWT_SECRET', secret)
    token = jwt.encode({
        'sub': str(subject), 'email': f'{subject}@tests.invalid',
        'iss': 'https://phase55.supabase.co/auth/v1', 'aud': 'authenticated',
        'role': 'authenticated', 'exp': datetime.now(timezone.utc) + timedelta(minutes=5),
    }, secret, algorithm='HS256')

    async def db_override():
        async with sessions() as db:
            yield db

    old = dict(app.dependency_overrides)
    app.dependency_overrides[get_db] = db_override
    try:
        async with AsyncClient(transport=ASGITransport(app=app), base_url='http://test') as client:
            headers = {'Authorization': f'Bearer {token}'}
            response = await client.get('/api/v1/users/me', headers=headers)
            assert response.status_code == 200, response.text
            profile_id = response.json()['id']
            response = await client.patch('/api/v1/users/me', headers=headers,
                                          json={'display_name': 'Updated student'})
            assert response.status_code == 200, response.text
            assert response.json()['display_name'] == 'Updated student'
            assert response.json()['id'] == profile_id
            assert (await client.get('/api/v1/users/me')).status_code == 401
    finally:
        app.dependency_overrides.clear()
        app.dependency_overrides.update(old)
        async with engine.begin() as db:
            await db.execute(text('DELETE FROM users WHERE supabase_user_id=:subject'), {'subject': subject})


async def test_readiness_fails_when_real_database_connection_fails(profiles_db):
    # A real PostgreSQL connection error, not a mocked DB exception. Never stops
    # or modifies the development DB to simulate an outage.
    url = make_url(os.environ['TEST_DATABASE_URL']).set(database='octane_phase55_absent_database')
    engine = create_async_engine(url, connect_args={'timeout': 5})
    sessions = async_sessionmaker(engine)

    async def unavailable_db():
        async with sessions() as db:
            yield db

    old = dict(app.dependency_overrides)
    app.dependency_overrides[get_db] = unavailable_db
    try:
        async with AsyncClient(transport=ASGITransport(app=app), base_url='http://test') as client:
            for path in ['/health', '/api/v1/health']:
                response = await client.get(path)
                assert response.status_code == 503, response.text
                assert response.json()['status'] == 'degraded'
                assert response.json()['database_connected'] is False
                assert response.json()['postgis_available'] is False
    finally:
        app.dependency_overrides.clear()
        app.dependency_overrides.update(old)
        await engine.dispose()
