import uuid

from fastapi import HTTPException
import httpx
import pytest
from pydantic import ValidationError
from sqlalchemy import text

from app.schemas.directions import DirectionsOrigin
from app.services import directions as routing
from .test_station_contributions import station_api, payload, LAT, LON

ORIGIN = DirectionsOrigin(latitude=LAT+.001, longitude=LON+.001)
DESTINATION = DirectionsOrigin(latitude=LAT, longitude=LON)


def provider_result():
    return dict(code='Ok', routes=[dict(distance=2400, duration=360,
        geometry=dict(type='LineString', coordinates=[
            [ORIGIN.longitude, ORIGIN.latitude], [LON+.001, LAT], [LON, LAT]]))],
        waypoints=[dict(distance=0), dict(distance=0)])


@pytest.fixture(autouse=True)
def clear_routing_state(monkeypatch):
    routing._cache.clear()
    monkeypatch.setattr(routing, '_cooldown_until', 0)
    yield
    routing._cache.clear()


def test_route_parser_validates_geometry_and_endpoints():
    result = routing.parse_route(provider_result(), uuid.uuid4(), ORIGIN, DESTINATION)
    assert result.distance_m == 2400 and result.duration_s == 360
    assert result.live_traffic is False and len(result.coordinates) == 3
    for change in [dict(code='NoRoute'), dict(code='NoSegment')]:
        with pytest.raises(HTTPException) as error:
            routing.parse_route(change, uuid.uuid4(), ORIGIN, DESTINATION)
        assert error.value.status_code == 422
    for geometry in [[], [[LON, LAT]], [[200, LAT], [LON, LAT]],
                     [[True, LAT], [LON, LAT]], [[0, 0], [1, 1]]]:
        data = provider_result()
        data['routes'][0]['geometry']['coordinates'] = geometry
        with pytest.raises(HTTPException) as error:
            routing.parse_route(data, uuid.uuid4(), ORIGIN, DESTINATION)
        assert error.value.status_code == 502
    for field in ['distance', 'duration']:
        data = provider_result()
        data['routes'][0][field] = -1
        with pytest.raises(HTTPException):
            routing.parse_route(data, uuid.uuid4(), ORIGIN, DESTINATION)


@pytest.mark.parametrize('values', [dict(latitude=91, longitude=LON),
    dict(latitude=LAT, longitude=float('nan')), dict(latitude=LAT, longitude=LON, url='https://example.invalid')])
def test_origin_rejects_invalid_or_extra_fields(values):
    with pytest.raises(ValidationError):
        DirectionsOrigin(**values)


async def test_upstream_identification_profile_and_no_automatic_retry(monkeypatch):
    calls = []
    real_client = httpx.AsyncClient
    def respond(request):
        calls.append(request)
        assert request.url.host == 'routing.openstreetmap.de'
        assert '/routed-car/route/v1/driving/' in request.url.path
        assert request.headers['user-agent'].startswith('Octane/')
        assert request.url.params['geometries'] == 'geojson'
        assert request.url.params['alternatives'] == 'false'
        assert request.url.params['steps'] == 'true'
        return httpx.Response(200, json=provider_result())
    monkeypatch.setattr(routing.httpx, 'AsyncClient',
        lambda **kwargs: real_client(transport=httpx.MockTransport(respond), **kwargs))
    result = await routing.fetch_route(uuid.uuid4(), ORIGIN, DESTINATION)
    assert result.distance_m == 2400 and len(calls) == 1


async def test_upstream_backoff_and_invalid_data_do_not_become_fake_routes(monkeypatch):
    calls = []
    real_client = httpx.AsyncClient
    def respond(request):
        calls.append(request)
        return httpx.Response(429, headers={'Retry-After': '120'})
    monkeypatch.setattr(routing.httpx, 'AsyncClient',
        lambda **kwargs: real_client(transport=httpx.MockTransport(respond), **kwargs))
    with pytest.raises(HTTPException) as error:
        await routing.fetch_route(uuid.uuid4(), ORIGIN, DESTINATION)
    assert error.value.status_code == 503
    assert error.value.headers['Retry-After'] == '120' and len(calls) == 1
    assert routing._cooldown_until > routing.time.monotonic()


async def test_public_route_is_private_ephemeral_and_cached(station_api, monkeypatch):
    client, headers, engine, *_ = station_api
    created = await client.post('/api/v1/stations', headers=headers, json=payload())
    station_id = created.json()['id']
    calls = []
    async def calculate(sid, origin, destination):
        calls.append(sid)
        return routing.parse_route(navigation_result(), sid, origin, destination)
    monkeypatch.setattr(routing, 'fetch_route', calculate)
    url = f'/api/v1/stations/{station_id}/directions'
    for _ in range(2):
        response = await client.post(url, json=ORIGIN.model_dump())
        assert response.status_code == 200, response.text
        assert response.headers['cache-control'] == 'private, no-store'
        assert response.json()['station_id'] == station_id
        assert response.json()['distance_m'] == 2400
        assert response.json()['steps'][1]['instruction'] == 'Turn right onto Test Road'
    assert len(calls) == 1
    assert (await client.post(url, json=dict(latitude=91, longitude=73))).status_code == 422
    assert (await client.post(f'/api/v1/stations/{uuid.uuid4()}/directions', json=ORIGIN.model_dump())).status_code == 404
    assert len(calls) == 1


def navigation_result():
    data = provider_result()
    points = data['routes'][0]['geometry']['coordinates']
    steps = []
    for index, kind in enumerate(['depart', 'turn', 'arrive']):
        steps.append(dict(distance=1200 if index < 2 else 0, duration=180 if index < 2 else 0,
            mode='driving', name='Test Road',
            geometry=dict(type='LineString', coordinates=points[index:index+2] if index < 2 else [points[-1]]),
            maneuver=dict(type=kind, modifier='right' if kind == 'turn' else '', location=points[index])))
    data['routes'][0]['legs'] = [dict(steps=steps)]
    return data


def test_navigation_steps_use_full_geometry_and_meaningful_instructions():
    data = navigation_result()
    data['routes'][0]['geometry']['coordinates'] = [[LON, LAT], [LON, LAT]]
    arrival = data['routes'][0]['legs'][0]['steps'][-1]['geometry']['coordinates']
    arrival.append(arrival[0])  # Real OSRM arrival repeats a zero-length endpoint.
    route = routing.parse_route(data, uuid.uuid4(), ORIGIN, DESTINATION)
    assert len(route.coordinates) == 3
    assert [s.point_index for s in route.steps] == [0, 1, 2]
    assert route.steps[1].instruction == 'Turn right onto Test Road'
    assert route.steps[-1].instruction == 'Route complete. Check the station entrance'
    step = data['routes'][0]['legs'][0]['steps'][1]
    step['maneuver'].update(type='roundabout', exit=3)
    assert routing.instruction(step)[0] == 'At the roundabout, take exit 3 onto Test Road'
    step['maneuver'].update(type='turn', modifier='uturn')
    assert 'U-turn when permitted' in routing.instruction(step)[0]


@pytest.mark.parametrize('invalid', ['gap', 'wrong_maneuver', 'no_arrival', 'negative_duration',
                                    'bad_modifier', 'distance_sum', 'too_many_steps'])
def test_invalid_navigation_steps_are_rejected(invalid):
    data = navigation_result()
    steps = data['routes'][0]['legs'][0]['steps']
    if invalid == 'gap': steps[1]['geometry']['coordinates'][0] = [LON+.01, LAT+.01]
    elif invalid == 'wrong_maneuver': steps[1]['maneuver']['location'] = [0, 0]
    elif invalid == 'no_arrival': steps[-1]['maneuver']['type'] = 'turn'
    elif invalid == 'negative_duration': steps[1]['duration'] = -1
    elif invalid == 'bad_modifier': steps[1]['maneuver']['modifier'] = 'invented'
    elif invalid == 'distance_sum': steps[1]['distance'] = 1
    elif invalid == 'too_many_steps': data['routes'][0]['legs'][0]['steps'] = steps*1000
    with pytest.raises(HTTPException) as error:
        routing.parse_route(data, uuid.uuid4(), ORIGIN, DESTINATION)
    assert error.value.status_code == 502


async def test_shared_postgres_gate_rejects_concurrent_provider_calls(station_api, monkeypatch):
    client, headers, engine, *_ = station_api
    created = await client.post('/api/v1/stations', headers=headers, json=payload())
    station_id = created.json()['id']
    async def unexpected(*args):
        raise AssertionError('Busy requests must not reach the provider')
    monkeypatch.setattr(routing, 'fetch_route', unexpected)
    async with engine.connect() as blocker:
        await blocker.execute(text('SELECT pg_advisory_xact_lock(:key)'), {'key': routing.GATE_KEY})
        try:
            response = await client.post(f'/api/v1/stations/{station_id}/directions', json=ORIGIN.model_dump())
            assert response.status_code == 429, response.text
            assert response.headers['retry-after'] == '2'
        finally:
            await blocker.rollback()
