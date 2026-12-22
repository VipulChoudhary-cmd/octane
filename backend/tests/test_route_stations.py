import uuid
from datetime import datetime, timezone
import pytest
from sqlalchemy import delete, text
from app.models.fuel_station import FuelStation
from app.models.osm_station_source import OsmStationSource
from app.schemas.directions import DirectionsOrigin, DirectionsPreview
from app.services import route_stations as discovery
from app.services import directions as routing
from app.services.external_ev import excluded_ids
from .test_station_contributions import station_api

LAT = 21.1
START, END = 79.1, 79.2


@pytest.fixture
async def trip_rows(station_api):
    engine = station_api[2]
    ids = {name: uuid.uuid4() for name in ('start','destination','fuel','ev','dual','far','behind','after','inactive')}
    ids['withdrawn'] = uuid.UUID(excluded_ids()[0])
    rows = [dict(id=ids[name],name='Synthetic trip '+name,lon=lon,lat=lat,
        source='EV_INDIA' if name in ('ev','withdrawn') else 'LEGACY',active=name!='inactive')
        for name,lon,lat in [('start',START,LAT),('destination',END,LAT),('fuel',79.12,LAT),
            ('ev',79.14,LAT+.004),('dual',79.16,LAT),('far',79.18,LAT+.02),
            ('behind',79.08,LAT),('after',79.22,LAT),('inactive',79.15,LAT),('withdrawn',79.17,LAT)]]
    async with engine.begin() as db:
        await db.execute(text("""INSERT INTO fuel_stations(id,name,operator,address,location,source,active)
            VALUES(:id,:name,'Synthetic trip operator','Isolated test fixture',
              ST_SetSRID(ST_MakePoint(:lon,:lat),4326)::geography,:source,:active)"""),rows)
        await db.execute(text("""INSERT INTO osm_station_sources(element_type,element_id,station_id,imported_at,tags)
            VALUES('node',:element,:sid,:now,'{"amenity":"fuel","socket:type2_combo":"2"}'::jsonb)"""),
            dict(element=uuid.uuid4().int%1_000_000_000+9_000_000_000_000,sid=ids['dual'],now=datetime.now(timezone.utc)))
    try:
        yield ids
    finally:
        async with engine.begin() as db:
            await db.execute(delete(OsmStationSource).where(OsmStationSource.station_id.in_(list(ids.values()))))
            await db.execute(delete(FuelStation).where(FuelStation.id.in_(list(ids.values()))))


def route(ids, reverse=False):
    start,end = (END,START) if reverse else (START,END)
    return DirectionsPreview(station_id=ids['start' if reverse else 'destination'],distance_m=10400,duration_s=700,
        coordinates=[(start,LAT),(end,LAT)],origin=DirectionsOrigin(latitude=LAT,longitude=start),
        destination=DirectionsOrigin(latitude=LAT,longitude=end),origin_snap_distance_m=0,destination_snap_distance_m=0)


async def test_route_corridor_orders_real_points_and_separates_fuel_ev_and_dual(station_api,trip_rows):
    async with station_api[3]() as db:
        result = await discovery.route_stations(db,route(trip_rows))
        assert result.available and not result.truncated
        assert [s.id for s in result.items] == [trip_rows[n] for n in ('fuel','ev','dual')]
        assert result.total_count == 3 and result.corridor_m == 1000
        fuel,ev,dual = result.items
        assert fuel.is_fuel and not fuel.is_ev
        assert ev.is_ev and not ev.is_fuel
        assert dual.is_fuel and dual.is_ev
        assert 0 < ev.offset_m < 1000 and ev.route_fraction == pytest.approx(.4,abs=.001)
        assert all(0 < s.route_fraction < 1 for s in result.items)
        assert not {'user_id','reported_at','availability','location'}.intersection(result.items[0].model_dump())


async def test_trip_order_follows_route_direction_not_proximity_to_start(station_api,trip_rows):
    async with station_api[3]() as db:
        result = await discovery.route_stations(db,route(trip_rows,True))
        assert result.available
        assert [s.id for s in result.items] == [trip_rows[n] for n in ('dual','ev','fuel')]


async def test_route_lookup_is_bounded_and_does_not_claim_complete_data(station_api,trip_rows,monkeypatch):
    monkeypatch.setattr(discovery,'MAX_STOPS',2)
    async with station_api[3]() as db:
        result = await discovery.route_stations(db,route(trip_rows))
        assert result.available and result.truncated and result.total_count==3
        assert len(result.items)==2


async def test_optional_query_failure_rolls_back_savepoint_and_restores_timeout(station_api,trip_rows,monkeypatch):
    monkeypatch.setattr(discovery,'station_query',lambda:text('SELECT 1/0'))
    async with station_api[3]() as db:
        before=await db.scalar(text("SELECT current_setting('statement_timeout')"))
        result=await discovery.route_stations(db,route(trip_rows))
        assert not result.available and not result.items
        assert await db.scalar(text('SELECT 7'))==7
        assert await db.scalar(text("SELECT current_setting('statement_timeout')"))==before


async def test_zero_length_route_has_no_intermediate_stops(trip_rows):
    value=route(trip_rows).model_copy(update=dict(distance_m=0,coordinates=[(START,LAT),(START,LAT)]))
    result=await discovery.route_stations(None,value)
    assert result.available and result.total_count==0 and not result.items


async def test_cached_road_route_rechecks_station_visibility_without_another_provider_call(station_api,trip_rows,monkeypatch):
    client,_,engine,*_=station_api
    routing._cache.clear()
    calls=[]
    async def fetch(sid,origin,destination):
        calls.append(sid)
        return route(trip_rows)
    monkeypatch.setattr(routing,'fetch_route',fetch)
    path=f"/api/v1/stations/{trip_rows['destination']}/directions"
    body=dict(latitude=LAT,longitude=START)
    try:
        first=await client.post(path,json=body)
        assert first.status_code==200,first.text
        assert first.json()['route_stations']['available']
        assert first.json()['route_stations']['total_count']==3
        assert next(iter(routing._cache.values()))[1].route_stations is None
        async with engine.begin() as db:
            await db.execute(text('UPDATE fuel_stations SET active=false WHERE id=:sid'),dict(sid=trip_rows['fuel']))
        second=await client.post(path,json=body)
        assert second.status_code==200 and second.json()['route_stations']['total_count']==2
        assert str(trip_rows['fuel']) not in {s['id'] for s in second.json()['route_stations']['items']}
        assert len(calls)==1 and second.headers['cache-control']=='private, no-store'
    finally:
        routing._cache.clear()


async def test_station_lookup_failure_does_not_discard_the_driving_route(station_api,trip_rows,monkeypatch):
    client,*_=station_api
    routing._cache.clear()
    async def fetch(*args): return route(trip_rows)
    monkeypatch.setattr(routing,'fetch_route',fetch)
    monkeypatch.setattr(discovery,'station_query',lambda:text('SELECT 1/0'))
    try:
        response=await client.post(f"/api/v1/stations/{trip_rows['destination']}/directions",json=dict(latitude=LAT,longitude=START))
        assert response.status_code==200,response.text
        assert response.json()['coordinates'] and not response.json()['route_stations']['available']
    finally:
        routing._cache.clear()


async def test_progress_measure_matches_mobile_distance_on_a_bent_route(station_api,trip_rows):
    original=route(trip_rows)
    points=[(START,LAT),(END,LAT),(END,LAT+.1)]
    length=routing.pair_distance(points[0],points[1])+routing.pair_distance(points[1],points[2])
    bent=original.model_copy(update=dict(coordinates=points,distance_m=length,
        destination=DirectionsOrigin(latitude=LAT+.1,longitude=END)))
    async with station_api[3]() as db:
        result=await discovery.route_stations(db,bent)
        assert result.available
        fuel=next(s for s in result.items if s.id==trip_rows['fuel'])
        expected=routing.pair_distance(points[0],(79.12,LAT))/length
        assert fuel.route_fraction==pytest.approx(expected,abs=.00001)


async def test_detailed_trip_with_many_vertices_keeps_station_lookup_usable(station_api,trip_rows):
    value=route(trip_rows)
    points=[(START+(END-START)*i/9999,LAT) for i in range(10000)]
    value=value.model_copy(update=dict(coordinates=points))
    async with station_api[3]() as db:
        result=await discovery.route_stations(db,value)
        assert result.available and result.total_count==3
        assert result.items[1].route_fraction==pytest.approx(.4,abs=.001)
