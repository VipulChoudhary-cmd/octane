import uuid
import pytest
from pydantic import ValidationError
from app.schemas.directions import DirectionsOrigin, TripDirectionsRequest
from app.services.route_stations import planning_metadata
from app.services import directions as routing
from .test_station_contributions import station_api
from .test_route_stations import trip_rows, route


def test_generic_fuel_station_does_not_imply_compatible_products():
    data = planning_metadata([{'amenity': 'fuel'}], [], uuid.uuid4())
    assert data == {'fuel_categories': [], 'connector_codes': []}


def test_explicit_products_and_connector_tags_feed_the_planner():
    data = planning_metadata([{'amenity': 'fuel', 'fuel:cng': 'yes', 'fuel:diesel': 'yes',
        'socket:type2_combo': '2'}], ['PETROL'], uuid.uuid4())
    assert data['fuel_categories'] == ['CNG', 'DIESEL', 'ELECTRIC', 'PETROL']
    assert data['connector_codes'] == ['type2_combo']


def test_conflicting_osm_tags_do_not_establish_a_product():
    data = planning_metadata([{'fuel:cng': 'yes'}, {'fuel:cng': 'no'}], [], uuid.uuid4())
    assert 'CNG' not in data['fuel_categories']


async def test_database_fuel_codes_not_generic_categories_establish_compatibility(station_api, trip_rows):
    from sqlalchemy import text
    from app.services.route_stations import route_stations
    async with station_api[2].begin() as db:
        await db.execute(text("""INSERT INTO station_fuel_types(station_id,fuel_type_id)
            SELECT :sid,id FROM fuel_types WHERE code IN ('PETROL','CNG')"""), {'sid': trip_rows['fuel']})
    async with station_api[3]() as db:
        result = await route_stations(db,route(trip_rows))
        item = next(s for s in result.items if s.id == trip_rows['fuel'])
        assert item.fuel_categories == ['CNG','PETROL']


@pytest.mark.parametrize('update', [dict(trip_id='bad'), dict(destination={'latitude': 91, 'longitude': 73}),
    dict(origin={'latitude': float('nan'), 'longitude': 73}), dict(vehicle={'registration': 'not accepted'})])
def test_trip_request_rejects_invalid_coordinates_and_unneeded_vehicle_data(update):
    data = dict(trip_id=str(uuid.uuid4()), origin=dict(latitude=19, longitude=73),
                destination=dict(latitude=18.52, longitude=73.85))
    with pytest.raises(ValidationError):
        TripDirectionsRequest(**(data | update))


async def test_trip_endpoint_uses_existing_free_gate_and_no_station_insert(station_api, monkeypatch):
    client, _, engine, *_ = station_api
    from sqlalchemy import text
    trip_id = str(uuid.uuid4())
    async with engine.connect() as db:
        before = await db.scalar(text('select count(*) from fuel_stations'))
    calls=[]
    async def calculate(sid, origin, destination):
        calls.append(sid)
        result=dict(code='Ok',routes=[dict(distance=1200,duration=120,
            geometry=dict(type='LineString',coordinates=[[origin.longitude,origin.latitude],
                [destination.longitude,destination.latitude]]))],waypoints=[dict(distance=0),dict(distance=0)])
        return routing.parse_route(result,sid,origin,destination)
    monkeypatch.setattr(routing,'fetch_route',calculate)
    routing._cache.clear()
    try:
        payload=dict(trip_id=trip_id,origin=dict(latitude=19,longitude=73),destination=dict(latitude=19.01,longitude=73.01))
        for _ in range(2):
            response=await client.post('/api/v1/directions/trip',json=payload)
            assert response.status_code==200,response.text
            assert response.headers['cache-control']=='private, no-store'
            assert response.json()['station_id']==trip_id
            assert response.json()['route_stations']['available']
        assert len(calls)==1
        async with engine.connect() as db:
            assert await db.scalar(text('select count(*) from fuel_stations')) == before
        payload['destination']['latitude']=10
        assert (await client.post('/api/v1/directions/trip',json=payload)).status_code==422
        assert len(calls)==1
    finally:
        routing._cache.clear()
