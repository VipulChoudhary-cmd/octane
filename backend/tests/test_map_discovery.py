"""Map counts, bounded responses, filters, and statewide density on real PostGIS."""
import json
import pytest
from sqlalchemy import text
from .test_station_contributions import station_api, payload, PETROL


async def test_map_dense_state_window_never_truncates_or_downloads_every_station(station_api):
    client, headers, engine, *_ = station_api
    created = await client.post('/api/v1/stations',headers=headers,json=payload())
    owner = created.json()['created_by']
    async with engine.begin() as db:
        await db.execute(text("""INSERT INTO fuel_stations(name,operator,address,location,created_by)
            SELECT 'State density test','Synthetic','Test only',
            ST_SetSRID(ST_MakePoint(74+(i%20)*0.02,18+(i/20)*0.02),4326)::geography,:owner
            FROM generate_series(0,349) i"""),dict(owner=owner))
    query=dict(south=15.6,west=72.6,north=22.1,east=80.95,zoom=7)
    response=await client.get('/api/v1/stations/map',params=query)
    assert response.status_code==200,response.text
    data=response.json()
    assert data['area_count'] == data['coverage_total'] >= 351
    assert len(data['clusters'])+len(data['stations']) <= 81
    assert sum(c['count'] for c in data['clusters'])+len(data['stations'])==data['area_count']
    assert len(response.content)<50000 and not data['has_more']
    # Even a high zoom with an accidentally huge extent stays bounded.
    high=(await client.get('/api/v1/stations/map',params=query|dict(zoom=20))).json()
    assert len(high['stations'])<=200
    assert sum(c['count'] for c in high['clusters'])+len(high['stations'])==high['area_count']
    local=(await client.get('/api/v1/stations/map',params=dict(south=19.0,west=73.0,north=19.06,east=73.04,zoom=14))).json()
    assert local['coverage_total']==data['coverage_total']
    assert local['area_count']<data['area_count'] and not local['clusters']
    # Query bounds wholly outside the service area still return the global total.
    outside=(await client.get('/api/v1/stations/map',params=dict(south=30,west=75,north=31,east=76))).json()
    assert outside['coverage_total']==data['coverage_total'] and outside['area_count']==0


async def test_map_filters_count_only_matching_stations_without_changing_total(station_api):
    client,headers,*_=station_api
    created=await client.post('/api/v1/stations',headers=headers,json=payload())
    assert created.status_code==201
    query=dict(south=19.047,west=73.025,north=19.051,east=73.029,zoom=14)
    all_data=(await client.get('/api/v1/stations/map',params=query)).json()
    filtered=(await client.get('/api/v1/stations/map',params=query|dict(fuel_type_ids=PETROL,hide_unavailable=True))).json()
    assert created.json()['id'] in {s['id'] for s in filtered['stations']}
    assert filtered['coverage_total']==all_data['coverage_total']
    assert filtered['area_count']==len(filtered['stations'])
    bad=await client.get('/api/v1/stations/map',params=query|dict(fuel_type_ids='00000000-0000-0000-0000-000000000099'))
    assert bad.status_code==422
    for params in [query|dict(north=18), query|dict(east=72),query|dict(zoom=30),query|dict(south='nan')]:
        assert (await client.get('/api/v1/stations/map',params=params)).status_code==422
