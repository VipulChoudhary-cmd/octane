import asyncio
from datetime import datetime, timedelta, timezone
import uuid
import pytest
from pydantic import ValidationError
from sqlalchemy import text
from app.models.user import User
from app.models.crowd_report import CrowdReport
from app.services.external_ev import excluded_ids
from app.api.v1.endpoints import crowd
from app.schemas.crowd import CrowdCreate
from app.services.station_contributions import check_scope
from .test_station_contributions import station_api, payload, LAT, LON


def report(**changes):
    return dict(level='LOW', submission_id=str(uuid.uuid4()), latitude=LAT, longitude=LON,
                gps_accuracy_meters=5) | changes


async def create_station(client, headers):
    r = await client.post('/api/v1/stations', headers=headers, json=payload())
    assert r.status_code == 201, r.text
    return r.json()['id']


@pytest.mark.parametrize('changes', [dict(level='FAKE'), dict(user_id=str(uuid.uuid4())),
    dict(reported_at='2099-01-01'), dict(gps_accuracy_meters=0), dict(gps_accuracy_meters=36),
    dict(latitude=float('nan')), dict(longitude=float('inf')), dict(submission_id='bad')])
def test_crowd_schema_rejects_invalid_or_privileged_fields(changes):
    with pytest.raises(ValidationError): CrowdCreate(**report(**changes))


async def test_public_empty_auth_required_and_latest_replay(station_api):
    client, headers, *_ = station_api
    sid = await create_station(client, headers)
    path = f'/api/v1/stations/{sid}/crowd'
    empty = await client.get(path)
    assert empty.status_code == 200 and empty.json()['level'] is None
    assert empty.json()['report_count'] == 0 and empty.json()['ttl_seconds'] == 3600
    assert empty.headers['cache-control'] == 'no-store'
    body = report()
    assert (await client.post(path, json=body)).status_code == 401
    first = await client.post(path, headers=headers, json=body)
    assert first.status_code == 201, first.text
    assert (datetime.fromisoformat(first.json()['expires_at']) - datetime.fromisoformat(first.json()['reported_at'])) == timedelta(hours=1)
    replay = await client.post(path, headers=headers, json=body)
    assert replay.status_code == 201 and replay.json() == first.json()
    conflict = await client.post(path, headers=headers, json=dict(body, level='BUSY'))
    assert conflict.status_code == 409
    limited = await client.post(path, headers=headers, json=report(level='MODERATE'))
    assert limited.status_code == 429 and 'retry-after' in limited.headers
    status = (await client.get(path)).json()
    assert status['level'] == 'LOW' and status['report_count'] == 1
    assert not {'user_id','latitude','longitude','submission_id','gps_accuracy_meters'}.intersection(status)


async def test_exact_hour_expiry_and_future_observations_are_hidden(station_api, monkeypatch):
    client, headers, engine, *_ = station_api
    sid = await create_station(client, headers)
    path = f'/api/v1/stations/{sid}/crowd'
    first = await client.post(path, headers=headers, json=report(level='BUSY'))
    assert first.status_code == 201, first.text
    start = datetime.fromisoformat(first.json()['reported_at'])
    monkeypatch.setattr(crowd, 'utc_now', lambda: start + timedelta(hours=1) - timedelta(microseconds=1))
    assert (await client.get(path)).json()['level'] == 'BUSY'
    monkeypatch.setattr(crowd, 'utc_now', lambda: start + timedelta(hours=1))
    assert (await client.get(path)).json()['level'] is None
    assert (await client.get(path)).json()['report_count'] == 0
    monkeypatch.setattr(crowd, 'utc_now', lambda: start - timedelta(seconds=1))
    assert (await client.get(path)).json()['level'] is None


async def test_report_updates_keep_one_row_and_expire_from_latest_time(station_api, monkeypatch):
    client, headers, engine, *_ = station_api
    sid = await create_station(client, headers)
    path = f'/api/v1/stations/{sid}/crowd'
    now = datetime.now(timezone.utc)
    monkeypatch.setattr(crowd, 'utc_now', lambda: now)
    assert (await client.post(path, headers=headers, json=report())).status_code == 201
    monkeypatch.setattr(crowd, 'utc_now', lambda: now + timedelta(minutes=5))
    update = await client.post(path, headers=headers, json=report(level='MODERATE'))
    assert update.status_code == 201, update.text
    status = (await client.get(path)).json()
    assert status['level'] == 'MODERATE' and status['report_count'] == 1
    async with engine.connect() as db:
        assert await db.scalar(text('SELECT count(*) FROM crowd_reports WHERE station_id=:sid'),dict(sid=uuid.UUID(sid))) == 1


async def test_distant_gps_and_hidden_stations_cannot_receive_crowd_reports(station_api):
    client, headers, engine, *_ = station_api
    sid = await create_station(client, headers)
    path = f'/api/v1/stations/{sid}/crowd'
    assert (await client.post(path, headers=headers, json=report(latitude=LAT + 0.02))).status_code == 422
    async with engine.begin() as db:
        await db.execute(text('UPDATE fuel_stations SET active=false WHERE id=:sid'),dict(sid=uuid.UUID(sid)))
    assert (await client.get(path)).status_code == 404
    assert (await client.post(path, headers=headers, json=report())).status_code == 404


async def test_concurrent_reports_cannot_bypass_account_cooldown(station_api):
    client, headers, *_ = station_api
    sid = await create_station(client, headers)
    path = f'/api/v1/stations/{sid}/crowd'
    results = await asyncio.gather(*(client.post(path, headers=headers, json=report(level=level)) for level in ('LOW','BUSY')))
    assert sorted(r.status_code for r in results) == [201,429]
    assert (await client.get(path)).json()['report_count'] == 1


async def test_station_creation_and_catalog_cover_maharashtra_beyond_nerul(station_api):
    client, headers, *_ = station_api
    for lat, lon in [(21.1458,79.0882),(18.5204,73.8567),(16.9944,73.3000)]:
        check_scope(lat, lon)
    with pytest.raises(Exception): check_scope(28.6139,77.2090)
    policy = (await client.get('/api/v1/fuel-types')).json()['station_creation_policy']
    assert policy['scope_south'] == 15.6 and policy['scope_north'] == 22.1
    assert policy['scope_west'] == 72.6 and policy['scope_east'] == 80.95
    r = await client.post('/api/v1/stations', headers=headers, json=payload(name='Synthetic Nagpur fixture',
        latitude=21.1458,longitude=79.0882,reporter_latitude=21.1458,reporter_longitude=79.0882))
    assert r.status_code == 201, r.text


async def test_latest_person_wins_without_exposing_identity_and_restricted_ids_are_hidden(station_api):
    client, headers, _, sessions, *_ = station_api
    sid = await create_station(client, headers)
    path = f'/api/v1/stations/{sid}/crowd'
    r = await client.post(path, headers=headers, json=report())
    assert r.status_code == 201, r.text
    other = User(email=f'{uuid.uuid4()}@crowd-tests.invalid',name='Synthetic second reporter')
    async with sessions() as db:
        db.add(other)
        await db.flush()
        db.add(CrowdReport(station_id=uuid.UUID(sid),user_id=other.id,level='BUSY',
            submission_id=uuid.uuid4(),reported_at=datetime.now(timezone.utc)))
        await db.commit()
    try:
        result = (await client.get(path)).json()
        assert result['level'] == 'BUSY' and result['report_count'] == 2
        assert other.email not in str(result) and str(other.id) not in str(result)
        hidden = excluded_ids()[0]
        assert (await client.get(f'/api/v1/stations/{hidden}/crowd')).status_code == 404
        assert (await client.post(f'/api/v1/stations/{hidden}/crowd',headers=headers,json=report())).status_code == 404
    finally:
        async with sessions() as db:
            await db.delete(other)
            await db.commit()


async def test_restricted_backend_role_can_read_and_write_but_not_delete_crowd(station_api):
    """Exercise the exact production grant/RLS migration, not the owner bypass."""
    import ast
    from pathlib import Path
    _, _, engine, *_ = station_api
    path = Path(__file__).resolve().parents[1]/'migrations/versions/20261222_10_crowd_runtime_access.py'
    upgrade = next(n for n in ast.parse(path.read_text()).body if isinstance(n,ast.FunctionDef) and n.name=='upgrade')
    sql = ast.literal_eval(upgrade.body[0].value.args[0])
    schema = 'crowd_role_test_'+uuid.uuid4().hex
    async with engine.connect() as db:
        transaction = await db.begin()
        try:
            await db.execute(text("DO $r$ BEGIN IF NOT EXISTS(SELECT 1 FROM pg_roles WHERE rolname='octane_runtime') THEN CREATE ROLE octane_runtime NOLOGIN; END IF; END $r$"))
            await db.execute(text(f'CREATE SCHEMA {schema}'))
            await db.execute(text(f'SET LOCAL search_path={schema},public'))
            await db.execute(text('CREATE TABLE crowd_reports(id integer PRIMARY KEY,level text NOT NULL)'))
            await db.execute(text('ALTER TABLE crowd_reports ENABLE ROW LEVEL SECURITY'))
            await db.execute(text('REVOKE ALL ON crowd_reports FROM PUBLIC'))
            await db.execute(text(f'GRANT USAGE ON SCHEMA {schema} TO octane_runtime'))
            await db.execute(text(sql))
            await db.execute(text('SET LOCAL ROLE octane_runtime'))
            await db.execute(text("INSERT INTO crowd_reports VALUES(1,'LOW')"))
            await db.execute(text("UPDATE crowd_reports SET level='BUSY' WHERE id=1"))
            assert await db.scalar(text('SELECT level FROM crowd_reports WHERE id=1')) == 'BUSY'
            assert not await db.scalar(text("SELECT has_table_privilege(current_user,'crowd_reports','DELETE')"))
        finally:
            await transaction.rollback()
