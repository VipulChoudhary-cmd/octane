"""Phase 8 contracts against isolated PostgreSQL/PostGIS and temporary image bytes."""
from datetime import datetime, timedelta, timezone
from io import BytesIO
import uuid

from fastapi.testclient import TestClient
from jose import jwt
from PIL import Image as PillowImage
import pytest
from sqlalchemy import event, text

from app.main import app
from app.api.v1.endpoints import history as endpoint, stations
from app.api.v1.endpoints.images import get_image_storage
from app.services.image_storage import FilesystemImageStorage
from .test_station_contributions import station_api, payload, PETROL, DIESEL, LAT, LON

NOW = datetime(2026, 12, 10, 12, tzinfo=timezone.utc)


@pytest.fixture
async def history(station_api, monkeypatch, tmp_path):
    client, headers, engine, sessions, subject, claims, secret = station_api
    monkeypatch.setattr(endpoint, "utc_now", lambda: NOW)
    monkeypatch.setattr(stations, "utc_now", lambda: NOW)
    created = await client.post('/api/v1/stations', headers=headers, json=payload())
    assert created.status_code == 201, created.text
    station = created.json()
    ids = sorted([uuid.uuid4() for _ in range(4)], reverse=True)
    async with engine.begin() as db:
        for index, report_id in enumerate(ids):
            await db.execute(text('''INSERT INTO availability_reports
                (id,station_id,user_id,reported_at,report_location,gps_accuracy_meters,
                 verification_distance_meters,verification_status)
                VALUES (:id,:station,:owner,:time,ST_SetSRID(ST_MakePoint(:lon,:lat),4326)::geography,5,0,:verification)'''),
                dict(id=report_id, station=station['id'], owner=station['created_by'],
                    time=NOW-timedelta(minutes=10 if index < 2 else 420),
                    lon=LON, lat=LAT, verification='MISMATCH' if index == 3 else 'VERIFIED'))
            for fuel, status in [(PETROL, 'LIMITED'), (DIESEL, 'UNAVAILABLE')]:
                await db.execute(text('''INSERT INTO availability_report_items(report_id,fuel_type_id,status)
                    VALUES (:report,:fuel,:status)'''), dict(report=report_id, fuel=fuel, status=status))
    storage = FilesystemImageStorage(tmp_path / 'photos')
    app.dependency_overrides[get_image_storage] = lambda: storage
    image = BytesIO()
    PillowImage.new('RGB', (8, 8), 'red').save(image, format='PNG')
    uploaded = await client.post(f'/api/v1/reports/{ids[0]}/images', headers=headers,
        files={'image_file': ('test.png', image.getvalue(), 'image/png')})
    assert uploaded.status_code == 201, uploaded.text
    other_subject = uuid.uuid4()
    other_claims = claims | dict(sub=str(other_subject), email=f'{other_subject}@phase8.invalid')
    other_headers = {'Authorization': 'Bearer ' + jwt.encode(other_claims, secret, algorithm='HS256')}
    try:
        yield dict(client=client, headers=headers, engine=engine, station=station['id'],
            owner=station['created_by'], ids=[str(i) for i in ids], image=uploaded.json(),
            other=other_headers, claims=claims, secret=secret)
    finally:
        async with engine.begin() as db:
            await db.execute(text('DELETE FROM users WHERE supabase_user_id=:id'), dict(id=other_subject))


def assert_private_absent(data):
    serialized = str(data)
    for private in ['user_id', 'created_by', 'email', 'supabase', 'report_location',
        'gps_accuracy', 'capture_location', 'storage_path', 'storage_bucket', 'notes', 'authorization']:
        assert private not in serialized.lower()


async def test_guest_details_complete_fuels_privacy_and_nearby_consistency(history):
    h = history
    response = await h['client'].get(f"/api/v1/stations/{h['station']}")
    assert response.status_code == 200, response.text
    data = response.json()
    assert_private_absent(data)
    assert data['source'] == 'COMMUNITY' and data['is_verified'] is False
    assert data['verification_status'] == 'COMMUNITY_ADDED'
    assert data['report_count'] == 3 and data['evidence_count'] == 1
    assert data['distance_m'] is None
    assert len(data['fuel_types']) == 2
    nearby = await h['client'].get('/api/v1/stations/nearby', params=dict(latitude=LAT, longitude=LON))
    same = next(s for s in nearby.json()['stations'] if s['id'] == h['station'])
    assert data['fuel_types'] == same['fuel_types']
    assert data['freshness_policy'] == nearby.json()['freshness_policy']


@pytest.mark.parametrize('path', ['', '/reports', '/evidence'])
@pytest.mark.parametrize('station,status', [('bad', 422), (str(uuid.uuid4()), 404)])
async def test_missing_and_invalid_stations(history, path, station, status):
    assert (await history['client'].get(f'/api/v1/stations/{station}{path}')).status_code == status


async def test_scope_and_unknown_no_reports(history):
    h = history
    async with h['engine'].begin() as db:
        await db.execute(text('DELETE FROM availability_reports WHERE station_id=:id'), dict(id=h['station']))
    # ON DELETE SET NULL evidence is no longer public and cannot establish counts.
    data = (await h['client'].get(f"/api/v1/stations/{h['station']}")).json()
    assert data['report_count'] == data['evidence_count'] == 0
    assert all(f['availability_status'] == 'UNKNOWN' and f['reported_at'] is None for f in data['fuel_types'])
    async with h['engine'].begin() as db:
        await db.execute(text('UPDATE fuel_stations SET location=ST_SetSRID(ST_MakePoint(73.1,19.1),4326)::geography WHERE id=:id'), dict(id=h['station']))
    for suffix in ['', '/reports', '/evidence']:
        assert (await h['client'].get(f"/api/v1/stations/{h['station']}{suffix}")).status_code == 404


@pytest.mark.parametrize('minutes,label', [(30, 'FRESH'), (31, 'RECENT'), (120, 'RECENT'),
    (121, 'AGING'), (360, 'AGING'), (361, 'STALE'), (-1, None)])
async def test_details_freshness_boundaries(history, minutes, label):
    h = history
    async with h['engine'].begin() as db:
        # Preserve original view semantics by making one eligible report latest.
        await db.execute(text('UPDATE availability_reports SET reported_at=:time WHERE station_id=:id'),
            dict(time=NOW-timedelta(days=2), id=h['station']))
        await db.execute(text('UPDATE availability_reports SET reported_at=:time WHERE id=:id'),
            dict(time=NOW-timedelta(minutes=minutes), id=h['ids'][0]))
    data = (await h['client'].get(f"/api/v1/stations/{h['station']}")).json()
    assert all(f['freshness'] == label for f in data['fuel_types'])
    assert data['fuel_types'][0]['availability_status'] == 'LIMITED'


async def test_history_ties_filter_relationships_pagination_and_privacy(history):
    h = history
    path = f"/api/v1/stations/{h['station']}/reports"
    first = (await h['client'].get(path, params=dict(limit=1, fuel_type_id=DIESEL))).json()
    assert first['has_more'] and first['items'][0]['id'] == h['ids'][0]
    report = first['items'][0]
    assert report['evidence_count'] == 1 and len(report['items']) == 2
    assert [f['fuel_type_id'] for f in report['items'] if f['matches_filter']] == [DIESEL]
    second = (await h['client'].get(path, params=dict(limit=1, offset=1))).json()
    assert second['items'][0]['id'] == h['ids'][1]
    rest = (await h['client'].get(path, params=dict(limit=100, offset=2))).json()
    assert [r['id'] for r in rest['items']] == [h['ids'][2]] and not rest['has_more']
    assert (await h['client'].get(path, params=dict(offset=100))) .json()['items'] == []
    assert_private_absent(first)
    assert (await h['client'].get(path, params=dict(fuel_type_id=str(uuid.uuid4())))).status_code == 422


@pytest.mark.parametrize('fuel,status', [('bad', 422), ('00000000-0000-0000-0000-000000000003', 200)])
async def test_history_invalid_or_unreported_fuel(history, fuel, status):
    response = await history['client'].get(f"/api/v1/stations/{history['station']}/reports", params=dict(fuel_type_id=fuel))
    assert response.status_code == status
    if status == 200:
        assert response.json()['items'] == [] and response.json()['has_more'] is False


@pytest.mark.parametrize('suffix', ['reports', 'evidence'])
@pytest.mark.parametrize('params', [dict(limit=0), dict(limit=101), dict(offset=-1), dict(limit=1.5), dict(offset=100001)])
async def test_public_page_validation(history, suffix, params):
    response = await history['client'].get(f"/api/v1/stations/{history['station']}/{suffix}", params=params)
    assert response.status_code == 422


@pytest.mark.parametrize('suffix', ['stats', 'reports', 'stations', 'evidence'])
@pytest.mark.parametrize('headers', [{}, {'Authorization': 'Bearer invalid'}])
def test_private_routes_reject_missing_or_invalid_jwt(suffix, headers):
    with TestClient(app) as client:
        assert client.get(f'/api/v1/users/me/{suffix}', headers=headers).status_code == 401


@pytest.mark.parametrize('kind', ['stats', 'reports', 'stations', 'evidence'])
async def test_owner_history_cross_account_empty_and_cache_policy(history, kind):
    h = history
    path = f'/api/v1/users/me/{kind}'
    response = await h['client'].get(path, headers=h['headers'])
    assert response.status_code == 200, response.text
    assert response.headers['cache-control'] == 'private, no-store'
    body = response.json()
    if kind == 'stats':
        assert body == dict(reports=4, stations=1, evidence=1)  # reports, not 8 items
    else:
        assert len(body['items']) == (4 if kind == 'reports' else 1)
        if kind == 'stations':
            assert body['items'][0]['is_verified'] is False
        if kind == 'evidence':
            assert body['items'][0]['report_id'] == h['ids'][0]
        page = await h['client'].get(path, headers=h['headers'], params=dict(limit=1, offset=1))
        assert len(page.json()['items']) == (1 if kind == 'reports' else 0)
        assert (await h['client'].get(path, headers=h['headers'], params=dict(limit=101))).status_code == 422
    assert_private_absent(body)
    other = (await h['client'].get(path, headers=h['other'])).json()
    assert other == dict(reports=0, stations=0, evidence=0) if kind == 'stats' else other['items'] == []


async def test_expired_jwt_rejected(history):
    h = history
    token = jwt.encode(h['claims'] | dict(exp=datetime.now(timezone.utc)-timedelta(minutes=1)), h['secret'], algorithm='HS256')
    assert (await h['client'].get('/api/v1/users/me/stats', headers={'Authorization': 'Bearer '+token})).status_code == 401


async def test_uploaded_evidence_public_private_and_hidden_after_mismatch(history):
    h = history
    path = f"/api/v1/stations/{h['station']}/evidence"
    data = (await h['client'].get(path)).json()
    assert len(data['items']) == 1 and len(data['items'][0]['items']) == 2
    assert data['items'][0]['id'] == h['image']['id']
    assert_private_absent(data)
    legacy = (await h['client'].get(f"/api/v1/stations/{h['station']}/images")).json()
    assert len(legacy) == 1  # Multi-fuel report does not duplicate a photograph.
    assert (await h['client'].get(h['image']['image_url'])).status_code == 200
    async with h['engine'].begin() as db:
        await db.execute(text("UPDATE availability_reports SET verification_status='MISMATCH' WHERE id=:id"), dict(id=h['ids'][0]))
    assert (await h['client'].get(path)).json()['items'] == []
    assert (await h['client'].get(h['image']['image_url'])).status_code == 404
    assert len((await h['client'].get('/api/v1/users/me/evidence', headers=h['headers'])).json()['items']) == 1


async def test_bounded_query_counts(history):
    h = history
    queries = []
    def capture(conn, cursor, statement, parameters, context, executemany):
        queries.append(statement)
    event.listen(h['engine'].sync_engine, 'before_cursor_execute', capture)
    try:
        for suffix, count in [('', 3), ('/reports', 3), ('/evidence', 3)]:
            queries.clear()
            response = await h['client'].get(f"/api/v1/stations/{h['station']}{suffix}")
            assert response.status_code == 200, response.text
            assert len(queries) == count
    finally:
        event.remove(h['engine'].sync_engine, 'before_cursor_execute', capture)


async def test_real_submission_updates_histories_and_statistics(station_api):
    client, headers, *_ = station_api
    created = await client.post('/api/v1/stations', headers=headers, json=payload())
    station = created.json()['id']
    assert (await client.get(f'/api/v1/stations/{station}/reports')).json()['items'] == []
    submitted = await client.post('/api/v1/reports/availability', headers=headers,
        json=dict(station_id=station, fuel_type_id=PETROL, availability_status='AVAILABLE',
            latitude=LAT, longitude=LON, gps_accuracy_meters=5))
    assert submitted.status_code == 201, submitted.text
    public = (await client.get(f'/api/v1/stations/{station}/reports')).json()['items']
    private = (await client.get('/api/v1/users/me/reports', headers=headers)).json()['items']
    assert public[0]['id'] == private[0]['id'] == submitted.json()['id']
    assert (await client.get('/api/v1/users/me/stats', headers=headers)).json() == dict(reports=1, stations=1, evidence=0)
