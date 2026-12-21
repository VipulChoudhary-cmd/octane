"""Directory normalization, attribution, conservative reconciliation and API scale."""
import uuid
from shapely.geometry import box
from scripts.import_ev_directories import reclaim_record,ocm_record,plan_records
from app.services.external_ev import directory,metadata,merge_connectors,linked_ids
from app.services.ev_charging import charging_metadata,ev_sql
from .test_station_contributions import station_api,LAT,LON


def record(name='Public EV',lat=19.03,lon=73.02,operator='Example'):
    return reclaim_record(dict(name=name,operator=operator,lat=lat,lng=lon,
        connectors=[dict(type='CCS2',power_kw=60,count=2)],sources=['Example locator'],access=[10]),'2026-12-01')


def test_normalization_preserves_reported_ratings_without_decoding_unknown_access_or_inventing_ports():
    data=record()
    assert data['connectors']==[dict(code='type2_combo',label='CCS2',output_kw=60,count=2)]
    assert data['access'] is None and data['license']=='ODbL 1.0'
    unknown=reclaim_record(dict(name='Unknown connector',operator='',lat=19,lng=73,
        connectors=[dict(type='Others',power_kw=-1,count=0)],sources=[]),'2026-12-01')
    assert unknown['connectors'][0]['label']=='Unspecified connector'
    assert unknown['connectors'][0]['output_kw'] is None and unknown['connectors'][0]['count'] is None
    conflict=merge_connectors([data['connectors'][0],dict(data['connectors'][0],count=3)])
    assert conflict[0]['count'] is None # Never sum conflicting directory quantities.


def test_reconciliation_retains_ids_blocks_ambiguous_sites_and_replays_without_new_rows():
    base=dict(id=str(uuid.uuid4()),name='Public EV',operator='Example',latitude=19.03,longitude=73.02,
        active=True,source='OSM',is_ev=True,verified=False,address='Existing address')
    incoming=[record(),record('New EV',19.04,73.04),record('Wrong state',21,79)]
    boundary=box(72.9,18.9,73.2,19.2)
    plan=plan_records(incoming,[base],boundary)
    assert plan['summary']['inserted']==1 and plan['summary']['matched_existing']==1
    assert plan['summary']['outside_boundary']==1
    assert plan['stations'][base['id']]['address']=='Existing address'
    replay=plan_records(incoming,[base,*plan['inserts']],boundary)
    assert replay['inserts']==[]
    ambiguous=plan_records([record('Different name',19.0301,73.02,operator='Different')],[base],boundary)
    assert not ambiguous['inserts'] and len(ambiguous['review'])==1
    inactive=plan_records([record()],[dict(base,active=False)],boundary)
    assert not inactive['inserts'] and inactive['review']


def test_ocm_rejects_unselected_provider_and_decommissioned_records():
    import pytest
    reference=dict(StatusTypes=[dict(ID=200,IsOperational=False)],ConnectionTypes=[],Operators=[],UsageTypes=[])
    for row in [dict(DataProviderID=2),dict(DataProviderID=1,StatusTypeID=200)]:
        with pytest.raises(ValueError): ocm_record(row,reference,'2026-04-22')


def test_published_reference_is_bounded_attributed_and_has_consistent_ids():
    from app.services.external_ev import excluded_ids
    data=directory(); details=metadata()
    assert len(data)==2877 and len(linked_ids())==16
    assert sum(not entry['existing'] for entry in data.values())==2861
    assert len(details)==len(data)
    assert not set(data).intersection(excluded_ids())
    assert sum(bool(info['connectors']) for info in details.values())==1583
    for sid,entry in data.items():
        uuid.UUID(sid)
        info=charging_metadata([],station_id=sid)
        assert info['is_ev'] and info['charging']['attributions']
        assert all(r['license'] in {'ODbL 1.0','CC BY 4.0'} for r in entry['records'])
        assert all('phone' not in r and 'UserComments' not in r for r in entry['records'])
    assert "source IN ('EV_INDIA','OCM')" in ev_sql('s')


async def test_external_station_is_filtered_and_enriched_without_extra_database_round_trips(station_api):
    from sqlalchemy import text,event
    client,_,engine,*_=station_api
    sid,entry=next((sid,e) for sid,e in directory().items() if not e['existing'] and details_have_connector(sid))
    statements=[]
    async with engine.begin() as db:
        await db.execute(text("""INSERT INTO fuel_stations(id,name,operator,address,source,location)
          VALUES (:id,'External directory fixture','Test external','Test',:source,
            ST_SetSRID(ST_MakePoint(:lon,:lat),4326)::geography) ON CONFLICT(id) DO NOTHING"""),
          dict(id=sid,source=entry['source'],lon=entry['longitude'],lat=entry['latitude']))
    try:
        def capture(*args): statements.append(args[2])
        event.listen(engine.sync_engine,'before_cursor_execute',capture)
        response=await client.get('/api/v1/stations/nearby',params=dict(latitude=entry['latitude'],longitude=entry['longitude'],ev_only=True))
        event.remove(engine.sync_engine,'before_cursor_execute',capture)
        assert response.status_code==200,response.text
        station=next(s for s in response.json()['stations'] if s['id']==sid)
        assert station['is_ev'] and station['charging']['connectors'] and station['charging']['attributions']
        assert len(statements)==2
    finally:
        if event.contains(engine.sync_engine,'before_cursor_execute',capture): event.remove(engine.sync_engine,'before_cursor_execute',capture)
        async with engine.begin() as db: await db.execute(text('DELETE FROM fuel_stations WHERE id=:id'),dict(id=sid))


def details_have_connector(sid): return bool(metadata()[sid]['connectors'])


def test_restricted_access_is_excluded_including_conflicting_nearby_venues():
    import pytest
    from scripts.import_ev_directories import restricted_access
    for access in ['private','Private - Staff','Public - Membership Required','customers',[20],[10,20]]:
        assert restricted_access(access)
        with pytest.raises(ValueError): reclaim_record(dict(name='Restricted fixture',lat=19,lng=73,access=access),'2026-12-01')
    for name in ['RBI Staff Quarters','firodia hostel','Police welfare','Employee Campus','Industrial Company Ltd']:
        with pytest.raises(ValueError): reclaim_record(dict(name=name,lat=19,lng=73,access=[10]),'2026-12-01')
    public=record()
    plan=plan_records([public],[],box(72,18,74,20),[dict(latitude=19.0301,longitude=73.02)])
    assert not plan['inserts'] and plan['summary']['restricted_venue_excluded']==1
    assert all(not restricted_access(r.get('access')) for e in directory().values() for r in e['records'])


async def test_excluded_records_have_no_public_station_navigation_or_duplicate_route(station_api):
    from sqlalchemy import text
    from app.services.external_ev import excluded_ids
    client,_,engine,*_=station_api
    sid=excluded_ids()[0]
    async with engine.begin() as db:
        await db.execute(text("""INSERT INTO fuel_stations(id,name,operator,address,source,location)
          VALUES (:id,'Hidden test fixture','Test','Synthetic','EV_INDIA',ST_SetSRID(ST_MakePoint(:lon,:lat),4326)::geography)"""),
          dict(id=sid,lon=LON,lat=LAT))
    try:
        assert (await client.get('/api/v1/stations/'+sid)).status_code==404
        assert (await client.post('/api/v1/stations/'+sid+'/directions',json=dict(latitude=LAT,longitude=LON))).status_code==404
        near=(await client.get('/api/v1/stations/nearby',params=dict(latitude=LAT,longitude=LON))).json()
        assert sid not in {s['id'] for s in near['stations']}
        duplicates=(await client.get('/api/v1/stations/duplicates',params=dict(latitude=LAT,longitude=LON,name='Hidden test fixture',brand='Test'))).json()
        assert sid not in {s['id'] for s in duplicates['candidates']}
    finally:
        async with engine.begin() as db: await db.execute(text('DELETE FROM fuel_stations WHERE id=:id'),dict(id=sid))
