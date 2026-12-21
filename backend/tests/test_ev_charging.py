"""EV classification is independent of known connector or stock data."""
import json
import uuid
import pytest
from sqlalchemy import text
from app.services.ev_charging import charging_metadata, output_kw
from app.services.osm_import import normalize_element
from .test_station_contributions import station_api, payload, LAT, LON


def test_ev_metadata_handles_unknown_counts_outputs_conflicts_and_restrictions():
    info = charging_metadata([dict(tags={'amenity':'charging_station','socket:type2_combo':'2',
        'socket:type2_combo:output':'60000 W','socket:chademo':'no','socket:type2':'yes',
        'socket:type2:output':'22 kW','access':'customers','fee':'yes'})])
    assert info['is_ev']
    assert info['charging']['connectors'] == [dict(code='type2_combo',label='CCS2',count=2,output_kw=60),
        dict(code='type2',label='Type 2',count=None,output_kw=22)]
    assert info['charging']['access']=='customers' and info['charging']['fee']=='yes'
    assert charging_metadata([dict(tags={'amenity':'charging_station'})])['is_ev']
    assert charging_metadata([dict(tags={'amenity':'fuel'})])['charging'] is None
    assert charging_metadata([],electric=True)['is_ev']
    conflict = charging_metadata([dict(tags={'socket:type2':'2'}),dict(tags={'socket:type2':'no'})])
    assert conflict['charging']['connectors']==[]
    for raw in ['no','-20 kW','22','NaN kW','2001 kW','22;43 kW']:
        assert output_kw(raw) is None
    assert output_kw('7,4 kW')==7.4


@pytest.fixture
async def ev_rows(station_api):
    engine=station_api[2]
    async def clean_rows():
        async with engine.begin() as db:
            clause="SELECT id FROM fuel_stations WHERE operator='Test EV' AND name IN ('EV 0','EV 1') AND created_by IS NULL"
            await db.execute(text('DELETE FROM osm_station_sources WHERE station_id IN ('+clause+')'))
            await db.execute(text('DELETE FROM fuel_stations WHERE id IN ('+clause+')'))
    await clean_rows()
    yield
    await clean_rows()


async def test_ev_filter_metadata_counts_clusters_details_and_navigation_scope(station_api,ev_rows):
    client, headers, engine, *_ = station_api
    bounds=dict(south=15.6,west=72.6,north=22.1,east=80.95,zoom=7)
    baseline=(await client.get('/api/v1/stations/map',params=bounds|dict(ev_only=True))).json()['area_count']
    station = (await client.post('/api/v1/stations', headers=headers, json=payload())).json()
    ids = [str(uuid.uuid4()) for _ in range(2)]
    async with engine.begin() as db:
        for i, sid in enumerate(ids):
            await db.execute(text("""INSERT INTO fuel_stations(id,name,operator,address,location,source)
              VALUES (:id,:name,'Test EV','Test only',ST_SetSRID(ST_MakePoint(:lon,:lat),4326)::geography,'OSM')"""),
              dict(id=sid,name='EV '+str(i),lon=LON+.002+i*.002,lat=LAT))
            tags={'amenity':'charging_station'}
            if i==1: tags.update({'socket:type2_combo':'2','socket:type2_combo:output':'60 kW'})
            await db.execute(text("""INSERT INTO osm_station_sources(element_type,element_id,station_id,imported_at,tags)
                VALUES ('node',:osm,:id,now(),CAST(:tags AS jsonb))"""),dict(osm=uuid.uuid4().int % 100000000000000,id=sid,tags=json.dumps(tags)))
    query=dict(latitude=LAT,longitude=LON,radius_m=5000,ev_only=True)
    near=await client.get('/api/v1/stations/nearby',params=query)
    assert near.status_code==200,near.text
    assert set(ids) <= {s['id'] for s in near.json()['stations']}
    assert station['id'] not in {s['id'] for s in near.json()['stations']}
    assert all(s['is_ev'] for s in near.json()['stations'])
    unknown=next(s for s in near.json()['stations'] if s['id']==ids[0])
    assert unknown['charging']['connectors']==[] and unknown['fuel_types']==[]
    detail=(await client.get('/api/v1/stations/'+ids[1])).json()
    assert detail['is_ev'] and detail['charging']['connectors'][0]['output_kw']==60
    all_data=(await client.get('/api/v1/stations/map',params=bounds)).json()
    ev=(await client.get('/api/v1/stations/map',params=bounds|dict(ev_only=True))).json()
    assert ev['coverage_total']==all_data['coverage_total']
    assert ev['ev_coverage_total']==ev['area_count']==baseline+2
    assert sum(c['count'] for c in ev['clusters'])==baseline+2
    pins=(await client.get('/api/v1/stations/map',params=dict(south=LAT-.01,west=LON-.01,north=LAT+.01,east=LON+.01,zoom=15,ev_only=True))).json()
    assert set(ids) <= {s['id'] for s in pins['stations']}
    assert all(s['is_ev'] for s in pins['stations'])
    # No booking endpoint or fabricated connector availability is exposed.
    assert all('available' not in c for c in detail['charging']['connectors'])


def test_ev_import_preserves_connector_tags_and_names_unknown_chargers():
    c=normalize_element(dict(type='node',id=987654321,lat=LAT,lon=LON,tags={
      'amenity':'charging_station','socket:type2':'2','socket:type2:output':'22 kW','network':'Test EV'}),{})
    assert c.name=='Unnamed EV charging station (OpenStreetMap)'
    assert c.tags['network']=='Test EV' and c.tags['socket:type2:output']=='22 kW'


async def test_ev_only_import_distinguishes_explicit_fuel_amenity_but_keeps_ev_overlap_review(station_api):
    from datetime import datetime, timezone
    from geoalchemy2.elements import WKTElement
    from app.models import FuelStation, OsmStationSource
    from app.services.osm_import import plan_import
    _, _, _, sessions, *_ = station_api
    async with sessions() as db:
        fuel=FuelStation(name='Synthetic fuel only',operator='Test',address='Test',source='OSM',
            is_verified=False,location=WKTElement(f'POINT({LON} {LAT+.03})',srid=4326))
        db.add(fuel); await db.flush()
        db.add(OsmStationSource(element_type='node',element_id=99987654321,station_id=fuel.id,
            imported_at=datetime.now(timezone.utc),tags={'amenity':'fuel'}))
        await db.flush()
        ev=dict(type='node',id=99987654322,lat=LAT+.03,lon=LON,tags={'amenity':'charging_station'})
        excluded=dict(type='node',id=99987654323,lat=LAT+.04,lon=LON,tags={'amenity':'fuel'})
        plan=await plan_import(db,dict(elements=[ev,excluded]),areas=['maharashtra'],ev_only=True)
        assert plan['summary']['inserts']==1 and plan['summary']['valid_candidates']==1
        assert str(fuel.id) in plan['candidates'][0]['separate_fuel_neighbors']
        second=dict(ev,id=99987654324,lat=LAT+.0301)
        overlap=await plan_import(db,dict(elements=[ev,second]),areas=['maharashtra'],ev_only=True)
        assert overlap['summary']['inserts']==0 and overlap['summary']['unresolved_conflicts']==2
