"""Phase 10: real independent PostgreSQL sessions, isolated data, synthetic JWTs.

These are server/transaction checks, not live Supabase or Android acceptance.
"""
import asyncio
from datetime import datetime, timedelta, timezone
from io import BytesIO
import os
import uuid
from unittest.mock import AsyncMock

from httpx import ASGITransport, AsyncClient
from jose import jwt
from PIL import Image as PillowImage
import pytest
from sqlalchemy import select, text
from sqlalchemy.engine import make_url
from sqlalchemy.ext.asyncio import async_sessionmaker, create_async_engine

from app.api.deps import get_db
from app.api.v1.endpoints.images import get_image_storage
from app.core.config import settings
from app.main import app
from app.models import AvailabilityReport, FuelStation, Image, User
from app.models.reliability import ContributionReceipt, FuelSuggestion, ModerationAudit
from app.services.contribution_reliability import fingerprint, transaction_lock
from app.services.image_storage import FilesystemImageStorage
from app.schemas.station import StationCreate
from scripts.import_osm_stations import execute_import
from scripts.manage_administrators import run as manage_role
from types import SimpleNamespace

PETROL = '00000000-0000-0000-0000-000000000001'
DIESEL = '00000000-0000-0000-0000-000000000002'
CNG = '00000000-0000-0000-0000-000000000003'
LAT, LON = 19.0525, 73.0325
PREFIX = '/api/v1'


def station_payload(**changes):
    return dict(name='Reliability isolated station', brand='Test operator', address='Isolated Nerul test',
        latitude=LAT, longitude=LON, reporter_latitude=LAT, reporter_longitude=LON,
        gps_accuracy_meters=5, fuel_type_ids=[PETROL, DIESEL]) | changes


def report_payload(station_id, **changes):
    return dict(station_id=station_id, fuel_type_id=PETROL, availability_status='AVAILABLE',
        latitude=LAT, longitude=LON, gps_accuracy_meters=5) | changes


def png():
    stream = BytesIO()
    PillowImage.new('RGB', (12, 12), 'orange').save(stream, format='PNG')
    return stream.getvalue()


@pytest.fixture
async def reliability_api(monkeypatch, tmp_path):
    url = os.getenv('TEST_DATABASE_URL')
    if not url:
        pytest.skip('Requires an isolated migrated PostGIS database')
    assert 'test' in make_url(url).database
    engine = create_async_engine(url)
    sessions = async_sessionmaker(engine, expire_on_commit=False)
    secret = 'phase10-isolated-synthetic-jwt-only'
    monkeypatch.setattr(settings, 'SUPABASE_URL', 'https://phase10.supabase.co')
    monkeypatch.setattr(settings, 'SUPABASE_JWT_ALGORITHM', 'HS256')
    monkeypatch.setattr(settings, 'SUPABASE_JWT_SECRET', secret)
    headers, subjects, ids = [], [], []
    storage = FilesystemImageStorage(tmp_path / 'evidence')

    async def database():
        async with sessions() as db:
            yield db

    old = dict(app.dependency_overrides)
    app.dependency_overrides[get_db] = database
    app.dependency_overrides[get_image_storage] = lambda: storage
    try:
        async with AsyncClient(transport=ASGITransport(app=app, raise_app_exceptions=False), base_url='http://test') as client:
            for _ in range(3):
                subject = uuid.uuid4()
                subjects.append(subject)
                claims = dict(sub=str(subject), email=f'{subject}@phase10-tests.invalid',
                    iss='https://phase10.supabase.co/auth/v1', aud='authenticated', role='authenticated',
                    exp=datetime.now(timezone.utc) + timedelta(minutes=10), user_metadata={'role': 'ADMIN'})
                headers.append({'Authorization': 'Bearer ' + jwt.encode(claims, secret, algorithm='HS256')})
                response = await client.get(PREFIX + '/users/me', headers=headers[-1])
                assert response.status_code == 200, response.text
                assert response.json()['role'] == 'USER'
                ids.append(uuid.UUID(response.json()['id']))
            async with engine.begin() as db:
                await db.execute(text("UPDATE users SET role='ADMIN' WHERE id=:id"), {'id': ids[2]})
            yield SimpleNamespace(client=client, engine=engine, sessions=sessions, headers=headers,
                users=ids, storage=storage, extra_stations=[], subjects=subjects)
    finally:
        app.dependency_overrides.clear()
        app.dependency_overrides.update(old)
        async with engine.begin() as db:
            await db.execute(text('DELETE FROM moderation_audit WHERE administrator_id = ANY(:ids) OR target_id = ANY(:ids)'), {'ids': ids})
            await db.execute(text('DELETE FROM fuel_suggestions WHERE user_id = ANY(:ids) OR decided_by = ANY(:ids)'), {'ids': ids})
            await db.execute(text('DELETE FROM images WHERE user_id = ANY(:ids)'), {'ids': ids})
            await db.execute(text('DELETE FROM availability_reports WHERE user_id = ANY(:ids)'), {'ids': ids})
            await db.execute(text('DELETE FROM fuel_stations WHERE created_by = ANY(:ids)'), {'ids': ids})
            await db.execute(text('DELETE FROM users WHERE id = ANY(:ids)'), {'ids': ids})
        await engine.dispose()


async def create_station(api, key=None, **changes):
    response = await api.client.post(PREFIX + '/stations', headers=api.headers[0] | ({'Idempotency-Key': key} if key else {}), json=station_payload(**changes))
    assert response.status_code == 201, response.text
    return response.json()['id']


async def post_report(api, station, *, key=None, account=0, **changes):
    return await api.client.post(PREFIX + '/reports/availability', headers=api.headers[account] | ({'Idempotency-Key': key} if key else {}), json=report_payload(station, **changes))


async def moderate(api, path, **changes):
    return await api.client.post(PREFIX + '/admin/' + path, headers=api.headers[2], json={'reason': 'Reviewed isolated test information', **changes})


@pytest.mark.parametrize('operation', ['REPORT', 'STATION'])
async def test_equivalent_replay_and_payload_conflict(reliability_api, operation):
    a = reliability_api
    key = str(uuid.uuid4())
    if operation == 'STATION':
        path, payload = '/stations', station_payload()
    else:
        path, payload = '/reports/availability', report_payload(await create_station(a))
    headers = a.headers[0] | {'Idempotency-Key': key}
    original = await a.client.post(PREFIX + path, headers=headers, json=payload)
    repeated = await a.client.post(PREFIX + path, headers=headers, json=payload)
    assert original.status_code == repeated.status_code == 201
    assert repeated.json() == original.json()
    changed = payload | ({'address': 'A different address'} if operation == 'STATION' else {'gps_accuracy_meters': 6})
    conflict = await a.client.post(PREFIX + path, headers=headers, json=changed)
    assert conflict.status_code == 409 and conflict.json()['detail']['code'] == 'IDEMPOTENCY_CONFLICT'


@pytest.mark.concurrency
@pytest.mark.parametrize('operation,keyed', [('REPORT', True), ('REPORT', False), ('STATION', True), ('STATION', False)])
async def test_concurrent_submissions_across_independent_sessions(reliability_api, operation, keyed):
    a = reliability_api
    path, payload = '/stations', station_payload()
    if operation == 'REPORT':
        path, payload = '/reports/availability', report_payload(await create_station(a))
    headers = a.headers[0] | ({'Idempotency-Key': str(uuid.uuid4())} if keyed else {})
    responses = await asyncio.gather(*(a.client.post(PREFIX + path, headers=headers, json=payload) for _ in range(8)))
    assert sorted(r.status_code for r in responses) == ([201] * 8 if keyed else [201] + [409] * 7), [r.text for r in responses]
    if keyed:
        assert len({r.json()['id'] for r in responses}) == 1
    async with a.sessions() as db:
        count = await db.scalar(text('SELECT count(*) FROM availability_reports WHERE user_id=:id') if operation == 'REPORT'
            else text('SELECT count(*) FROM fuel_stations WHERE created_by=:id'), {'id': a.users[0]})
        assert count == 1


@pytest.mark.concurrency
async def test_lock_blocks_other_connection_and_releases_after_rollback(reliability_api):
    async with reliability_api.sessions() as first, reliability_api.sessions() as second:
        assert await first.scalar(text('SELECT pg_backend_pid()')) != await second.scalar(text('SELECT pg_backend_pid()'))
        await transaction_lock(first, 'phase10', 'rollback')
        waiter = asyncio.create_task(transaction_lock(second, 'phase10', 'rollback'))
        await asyncio.sleep(.1)
        assert not waiter.done()
        await first.rollback()
        await asyncio.wait_for(waiter, timeout=3)
        await second.commit()


async def test_receipt_scope_users_operations_and_different_reports(reliability_api):
    a = reliability_api
    key = str(uuid.uuid4())
    station = await create_station(a, key)
    first, other = await asyncio.gather(post_report(a, station, key=key), post_report(a, station, key=key, account=1))
    assert first.status_code == other.status_code == 201
    assert first.json()['id'] != other.json()['id']
    for changes in [{'availability_status': 'UNAVAILABLE'}, {'fuel_type_id': DIESEL}]:
        assert (await post_report(a, station, **changes)).status_code == 201


@pytest.mark.parametrize('operation', ['REPORT', 'STATION'])
async def test_failed_contribution_has_no_receipt_and_can_retry(reliability_api, monkeypatch, operation):
    a = reliability_api
    key = str(uuid.uuid4())
    path, payload = '/stations', station_payload()
    if operation == 'REPORT':
        path, payload = '/reports/availability', report_payload(await create_station(a))
    # Fail only receipt insertion, after the contribution has been flushed.
    from sqlalchemy import event
    def fail_receipt(conn, cursor, statement, parameters, context, executemany):
        if statement.startswith('INSERT INTO contribution_receipts'):
            raise RuntimeError('injected transaction failure')
    event.listen(a.engine.sync_engine, 'before_cursor_execute', fail_receipt)
    try:
        failed = await a.client.post(PREFIX + path, headers=a.headers[0] | {'Idempotency-Key': key}, json=payload)
        assert failed.status_code == 500
    finally:
        event.remove(a.engine.sync_engine, 'before_cursor_execute', fail_receipt)
    async with a.sessions() as db:
        assert await db.get(ContributionReceipt, (a.users[0], operation, uuid.UUID(key))) is None
        table = 'availability_reports' if operation == 'REPORT' else 'fuel_stations'
        column = 'user_id' if operation == 'REPORT' else 'created_by'
        assert await db.scalar(text(f'SELECT count(*) FROM {table} WHERE {column}=:id'), {'id': a.users[0]}) == 0
    retried = await a.client.post(PREFIX + path, headers=a.headers[0] | {'Idempotency-Key': key}, json=payload)
    assert retried.status_code == 201, retried.text


@pytest.mark.parametrize('path', ['stations', 'reports', 'evidence', 'fuel-suggestions', 'audit'])
@pytest.mark.parametrize('identity,expected', [('guest', 401), ('invalid', 401), ('ordinary', 403), ('administrator', 200)])
async def test_every_admin_list_requires_trusted_role(reliability_api, path, identity, expected):
    a = reliability_api
    headers = {} if identity == 'guest' else {'Authorization': 'Bearer invalid'} if identity == 'invalid' else a.headers[2 if identity == 'administrator' else 0]
    response = await a.client.get(PREFIX + '/admin/' + path, headers=headers)
    assert response.status_code == expected, response.text
    if expected == 200:
        assert response.headers['cache-control'] == 'private, no-store'


async def test_revocation_and_role_assignment_cannot_be_requested_by_client(reliability_api):
    a = reliability_api
    assert (await a.client.patch(PREFIX + '/users/me', headers=a.headers[0], json={'role': 'ADMIN', 'display_name': 'Student'})).status_code == 422
    async with a.engine.begin() as db:
        await db.execute(text("UPDATE users SET role='USER' WHERE id=:id"), {'id': a.users[2]})
    assert (await a.client.get(PREFIX + '/admin/audit', headers=a.headers[2])).status_code == 403


async def test_station_verification_audit_preserves_identity_and_ownership(reliability_api):
    a = reliability_api
    station = await create_station(a)
    for action, verified in [('verify', True), ('unverify', False)]:
        response = await moderate(a, f'stations/{station}/verification/{action}')
        assert response.status_code == 200, response.text
        detail = (await a.client.get(PREFIX + f'/stations/{station}')).json()
        assert detail['id'] == station and detail['is_verified'] == verified and detail['source'] == 'COMMUNITY'
        nearby = (await a.client.get(PREFIX + '/stations/nearby', params={'latitude': LAT, 'longitude': LON, 'radius_m': 50,
            'verification': 'VERIFIED' if verified else 'UNVERIFIED'})).json()['stations']
        assert station in {s['id'] for s in nearby}
    async with a.sessions() as db:
        assert (await db.get(FuelStation, uuid.UUID(station))).created_by == a.users[0]
        assert len((await db.scalars(select(ModerationAudit).where(ModerationAudit.target_id == uuid.UUID(station)))).all()) == 2


async def test_fuel_management_unknown_disable_reactivate_history(reliability_api):
    a = reliability_api
    station = await create_station(a)
    assert (await moderate(a, f'stations/{station}/fuels', fuel_type_id=CNG)).status_code == 200
    assert (await moderate(a, f'stations/{station}/fuels', fuel_type_id=CNG)).status_code == 409
    assert (await moderate(a, f'stations/{station}/fuels', fuel_type_id=str(uuid.uuid4()))).status_code == 422
    detail = (await a.client.get(PREFIX + f'/stations/{station}')).json()
    assert next(f for f in detail['fuel_types'] if f['id'] == CNG)['availability_status'] == 'UNKNOWN'
    report = await post_report(a, station, fuel_type_id=CNG)
    assert report.status_code == 201
    for active in [False, True]:
        response = await a.client.patch(PREFIX + f'/admin/stations/{station}/fuels/{CNG}', headers=a.headers[2], json={'active': active, 'reason': 'Reviewed isolated fuel evidence'})
        assert response.status_code == 200, response.text
        detail = (await a.client.get(PREFIX + f'/stations/{station}')).json()
        assert (CNG in {f['id'] for f in detail['fuel_types']}) == active
        if not active:
            assert (await post_report(a, station, fuel_type_id=CNG, availability_status='LIMITED')).status_code == 422
            filtered = (await a.client.get(PREFIX + '/stations/nearby', params={'latitude': LAT, 'longitude': LON, 'radius_m': 50, 'fuel_type_id': CNG})).json()['stations']
            assert station not in {s['id'] for s in filtered}
    assert (await a.client.get(PREFIX + f'/stations/{station}/reports')).json()['items'][0]['id'] == report.json()['id']


@pytest.mark.concurrency
@pytest.mark.parametrize('decision', ['approve', 'reject'])
async def test_suggestion_is_private_pending_and_concurrent_decision_is_atomic(reliability_api, decision):
    a = reliability_api
    station = await create_station(a)
    path = PREFIX + f'/stations/{station}/fuel-suggestions'
    assert (await a.client.post(path, json={'fuel_type_id': CNG})).status_code == 401
    assert (await a.client.post(path, headers=a.headers[0], json={'fuel_type_id': PETROL})).status_code == 409
    assert (await a.client.post(path, headers=a.headers[0], json={'fuel_type_id': str(uuid.uuid4())})).status_code == 422
    first = await a.client.post(path, headers=a.headers[0], json={'fuel_type_id': CNG})
    assert first.status_code == 201, first.text
    repeated = await a.client.post(path, headers=a.headers[0], json={'fuel_type_id': CNG})
    assert repeated.json()['id'] == first.json()['id']
    assert (await a.client.post(path, headers=a.headers[1], json={'fuel_type_id': CNG})).status_code == 409
    assert (await a.client.get(path + '/me', headers=a.headers[1])).json()['items'] == []
    responses = await asyncio.gather(*(moderate(a, f'fuel-suggestions/{first.json()["id"]}/{decision}') for _ in range(4)))
    assert sorted(r.status_code for r in responses) == [200, 409, 409, 409], [r.text for r in responses]
    detail = (await a.client.get(PREFIX + f'/stations/{station}')).json()
    assert (CNG in {f['id'] for f in detail['fuel_types']}) == (decision == 'approve')
    assert detail['report_count'] == 0


async def test_moderation_falls_back_then_unknown_and_restores_without_rewriting_geography(reliability_api):
    a = reliability_api
    station = await create_station(a)
    old = await post_report(a, station)
    latest = await post_report(a, station, availability_status='UNAVAILABLE')
    async with a.engine.begin() as db:
        await db.execute(text("UPDATE availability_reports SET reported_at=NOW()-interval '45 minutes' WHERE id=:id"), {'id': old.json()['id']})
    for report, expected, freshness in [(latest, 'AVAILABLE', 'RECENT'), (old, 'UNKNOWN', None)]:
        assert (await moderate(a, f'reports/{report.json()["id"]}/hide')).status_code == 200
        detail = (await a.client.get(PREFIX + f'/stations/{station}')).json()
        fuel = next(f for f in detail['fuel_types'] if f['id'] == PETROL)
        assert (fuel['availability_status'], fuel['freshness']) == (expected, freshness)
        nearby = (await a.client.get(PREFIX + '/stations/nearby', params={'latitude': LAT, 'longitude': LON, 'radius_m': 50})).json()['stations'][0]
        assert nearby['fuel_types'] == detail['fuel_types']
    assert (await a.client.get(PREFIX + f'/stations/{station}/reports')).json()['items'] == []
    private = (await a.client.get(PREFIX + '/users/me/reports', headers=a.headers[0])).json()['items']
    assert len(private) == 2 and all(i['moderation_state'] == 'HIDDEN' and not i['publicly_visible'] for i in private)
    assert all(i['verification_status'] == 'VERIFIED' and i['moderation_reason'] for i in private)
    assert (await moderate(a, f'reports/{latest.json()["id"]}/restore')).status_code == 200
    assert (await a.client.get(PREFIX + f'/stations/{station}')).json()['fuel_types'][0]['availability_status'] == 'UNAVAILABLE'


@pytest.mark.concurrency
async def test_concurrent_upload_one_file_and_hidden_content_protected_everywhere(reliability_api):
    a = reliability_api
    station = await create_station(a)
    report = (await post_report(a, station)).json()['id']
    path = PREFIX + f'/reports/{report}/images'
    async def upload(account=0):
        return await a.client.post(path, headers=a.headers[account], files={'image_file': ('evidence.png', png(), 'image/png')})
    responses = await asyncio.gather(*(upload() for _ in range(6)))
    assert sorted(r.status_code for r in responses) == [200] * 5 + [201], [r.text for r in responses]
    assert len({r.json()['id'] for r in responses}) == 1
    image = responses[0].json()['id']
    review = (await a.client.get(PREFIX + '/admin/reports', headers=a.headers[2])).json()['items']
    assert next(r for r in review if r['id'] == report)['evidence_ids'] == [image]
    assert len(list(a.storage.directory.iterdir())) == 1
    assert (await upload(1)).status_code == 403
    for target in [f'evidence/{image}', f'reports/{report}']:
        assert (await moderate(a, target + '/hide')).status_code == 200
        assert (await a.client.get(PREFIX + f'/images/{image}')).status_code == 404
        for suffix in ['/evidence', '/images']:
            data = (await a.client.get(PREFIX + f'/stations/{station}' + suffix)).json()
            assert (data['items'] if isinstance(data, dict) else data) == []
        assert (await a.client.get(PREFIX + f'/stations/{station}')).json()['evidence_count'] == 0
        assert (await a.client.get(PREFIX + f'/reports/{report}/images')).json() == []
        personal = (await a.client.get(PREFIX + '/users/me/evidence', headers=a.headers[0])).json()['items'][0]
        assert personal['image_url'] is None and personal['publicly_visible'] is False
        assert (await a.client.get(PREFIX + f'/admin/evidence/{image}/image', headers=a.headers[2])).status_code == 200
        assert (await a.client.get(PREFIX + f'/admin/evidence/{image}/image', headers=a.headers[1])).status_code == 403
        if target.startswith('reports'):
            assert (await upload()).status_code == 409
        assert (await moderate(a, target + '/restore')).status_code == 200
    assert (await a.client.get(PREFIX + f'/images/{image}')).status_code == 200
    stats = (await a.client.get(PREFIX + '/users/me/stats', headers=a.headers[0])).json()
    assert stats == {'reports': 1, 'stations': 1, 'evidence': 1}


@pytest.mark.parametrize('path', ['stations/{id}/verification/verify', 'reports/{id}/hide', 'evidence/{id}/hide', 'fuel-suggestions/{id}/approve'])
async def test_invalid_reason_and_ordinary_user_mutation_rejected(reliability_api, path):
    a = reliability_api
    path = PREFIX + '/admin/' + path.format(id=uuid.uuid4())
    assert (await a.client.post(path, headers=a.headers[0], json={'reason': 'valid test reason'})).status_code == 403
    assert (await a.client.post(path, headers=a.headers[2], json={'reason': '  '})).status_code == 422


@pytest.mark.concurrency
async def test_import_and_community_creation_share_transaction_lock(reliability_api):
    a = reliability_api
    element_id = uuid.uuid4().int % 1000000000 + 8000000000
    data = {'version': .6, 'elements': [{'type': 'node', 'id': element_id, 'lat': LAT, 'lon': LON, 'tags': {'amenity': 'fuel', 'name': 'Isolated imported station'}}]}
    try:
        responses = await asyncio.gather(create_station_maybe(a), execute_import(a.sessions, data, apply=True))
        response, imported = responses
        assert (response.status_code, imported['summary']['inserts']) in [(201, 0), (409, 1)]
    finally:
        async with a.engine.begin() as db:
            station = await db.scalar(text('SELECT station_id FROM osm_station_sources WHERE element_id=:id'), {'id': element_id})
            if station:
                await db.execute(text('DELETE FROM osm_station_sources WHERE element_id=:id'), {'id': element_id})
                await db.execute(text('DELETE FROM fuel_stations WHERE id=:id'), {'id': station})


async def create_station_maybe(a):
    return await a.client.post(PREFIX + '/stations', headers=a.headers[0], json=station_payload())


def test_fingerprint_treats_id_lists_as_sets_but_location_as_material():
    first = StationCreate(**station_payload())
    reordered = StationCreate(**station_payload(fuel_type_ids=[DIESEL, PETROL]))
    moved = StationCreate(**station_payload(longitude=LON + .00001))
    assert fingerprint(first) == fingerprint(reordered) != fingerprint(moved)


async def test_trusted_cli_grant_show_revoke_and_audit_only_on_selected_account(reliability_api, monkeypatch, capsys):
    a = reliability_api
    monkeypatch.setattr('scripts.manage_administrators.AsyncSessionLocal', a.sessions)
    for action, expected in [('grant', 'ADMIN'), ('show', 'ADMIN'), ('revoke', 'USER')]:
        await manage_role(SimpleNamespace(action=action, user_id=a.users[0], reason='Explicit isolated account role test'))
        async with a.sessions() as db:
            assert (await db.get(User, a.users[0])).role == expected
            assert (await db.get(User, a.users[1])).role == 'USER'
    async with a.sessions() as db:
        records = (await db.scalars(select(ModerationAudit).where(ModerationAudit.target_id == a.users[0]))).all()
        assert len(records) == 2 and all(r.source == 'LOCAL_CLI' and r.administrator_id is None for r in records)
    assert 'Bearer' not in capsys.readouterr().out
    for identity in [None, uuid.uuid4()]:
        with pytest.raises(ValueError):
            await manage_role(SimpleNamespace(action='grant', user_id=identity, reason='Explicit test target'))


async def test_evidence_database_failure_compensates_file_and_rolls_back(reliability_api):
    a = reliability_api
    station = await create_station(a)
    report = (await post_report(a, station)).json()['id']
    from sqlalchemy import event
    def fail_image(conn, cursor, statement, parameters, context, executemany):
        if statement.startswith('INSERT INTO images'):
            raise RuntimeError('injected evidence failure')
    event.listen(a.engine.sync_engine, 'before_cursor_execute', fail_image)
    try:
        response = await a.client.post(PREFIX + f'/reports/{report}/images', headers=a.headers[0], files={'image_file': ('valid.png', png(), 'image/png')})
        assert response.status_code == 500
        assert list(a.storage.directory.iterdir()) == []
        async with a.sessions() as db:
            assert await db.scalar(select(Image.id).where(Image.report_id == uuid.UUID(report))) is None
    finally:
        event.remove(a.engine.sync_engine, 'before_cursor_execute', fail_image)


async def test_moderation_audit_failure_rolls_back_state(reliability_api):
    a = reliability_api
    station = await create_station(a)
    from sqlalchemy import event
    def fail_audit(conn, cursor, statement, parameters, context, executemany):
        if statement.startswith('INSERT INTO moderation_audit'):
            raise RuntimeError('injected audit failure')
    event.listen(a.engine.sync_engine, 'before_cursor_execute', fail_audit)
    try:
        assert (await moderate(a, f'stations/{station}/verification/verify')).status_code == 500
    finally:
        event.remove(a.engine.sync_engine, 'before_cursor_execute', fail_audit)
    async with a.sessions() as db:
        assert (await db.get(FuelStation, uuid.UUID(station))).is_verified is False


@pytest.mark.parametrize('table,column,value', [('availability_reports', 'moderation_state', 'INVALID'), ('images', 'moderation_state', 'INVALID'), ('fuel_suggestions', 'state', 'INVALID')])
async def test_database_enforces_moderation_state_constraints(reliability_api, table, column, value):
    # Constraint definitions are checked even if there is no evidence row yet;
    # report/suggestion updates additionally exercise real constraint failures.
    a = reliability_api
    async with a.sessions() as db:
        constraints = (await db.execute(text("SELECT pg_get_constraintdef(oid) FROM pg_constraint WHERE conrelid=to_regclass(:table) AND contype='c'"), {'table': table})).scalars().all()
        assert any(column in c and 'VISIBLE' in c if column == 'moderation_state' else column in c and 'PENDING' in c for c in constraints)
    if table == 'images':
        return
    station = await create_station(a)
    if table == 'availability_reports':
        identifier = (await post_report(a, station)).json()['id']
    else:
        identifier = (await a.client.post(PREFIX + f'/stations/{station}/fuel-suggestions', headers=a.headers[0], json={'fuel_type_id': CNG})).json()['id']
    from sqlalchemy.exc import IntegrityError
    async with a.sessions() as db:
        with pytest.raises(IntegrityError):
            await db.execute(text(f'UPDATE {table} SET {column}=:value WHERE id=:id'), {'value': value, 'id': identifier})
        await db.rollback()
