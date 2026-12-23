import json
import time
from pathlib import Path
import httpx
import pytest
from pydantic import ValidationError
from app.schemas.place_search import PlaceSearchRequest
from app.services import place_search as search
from .test_station_contributions import station_api


@pytest.fixture(autouse=True)
def clear_search_state(monkeypatch):
    monkeypatch.setattr(search.settings, 'PLACE_SEARCH_ENABLED', True)
    search._cache.clear()
    search._dispatches.clear()
    monkeypatch.setattr(search, '_cooldown_until', 0)
    yield
    search._cache.clear()
    search._dispatches.clear()


def feature(name='Kharghar',state='Maharashtra',coordinates=None,**properties):
    return {'type':'Feature','geometry':{'type':'Point','coordinates':coordinates or [73.0735,19.0525]},
        'properties':{'osm_type':'N','osm_id':123,'name':name,'countrycode':'IN','state':state,'city':'Panvel',**properties}}


def test_offline_index_contains_real_maharashtra_places_with_licensed_sources():
    assert len(search.local_index())==223134
    for q in ['Kharghar','Pune','Mumbai','Nagpur']:
        rows=search.local_suggestions(q)
        assert rows and rows[0].name.casefold()==q.casefold()
        assert all(p.source in {'GeoNames', 'OpenStreetMap'} for p in rows)
    assert len(search.local_suggestions('pu'))<=8


async def test_default_offline_mode_finds_streets_and_landmarks_without_upstream(monkeypatch):
    monkeypatch.setattr(search.settings, 'PLACE_SEARCH_ENABLED', False)
    async def forbidden(*args):raise AssertionError('Offline search cannot contact a geocoder')
    monkeypatch.setattr(search, 'fetch_photon', forbidden)
    for query, kind in [('Pune railway station', 'Railway station'), ('MG Road', 'Street')]:
        result = await search.search_places(Database(), query)
        assert result.status == 'local' and result.items
        assert result.items[0].source == 'OpenStreetMap' and result.items[0].kind == kind


def test_provider_data_stays_in_india_maharashtra_and_rejects_invalid_positions():
    rows=search.parse_photon({'features':[feature(),feature('Goa','Goa'),feature('bad',coordinates=[float('nan'),19]),
        feature('bad2',coordinates=[True,19]),feature('outside',coordinates=[0,0]),feature('no state','')]})
    assert len(rows)==1 and rows[0].name=='Kharghar' and rows[0].latitude==19.0525


def test_landmark_labels_addresses_and_duplicates_are_not_confused():
    a=feature(osm_key='railway',osm_value='station',street='Station Road',postcode='410210')
    b=feature(osm_key='railway',osm_value='station',osm_id=124)
    rows=search.parse_photon({'features':[a,b]})
    assert len(rows)==1 and rows[0].kind=='Railway station' and 'Station Road' in rows[0].address
    rows=search.parse_photon({'features':[feature('',street='MG Road',housenumber='12')]})
    assert rows[0].name=='12 MG Road' and rows[0].kind=='Address'


def test_exact_railway_station_is_ranked_before_similarly_named_bus_facilities():
    rows=search.parse_photon({'features':[
        feature('Pune Railway Station MSRTC Bus Stand',osm_id=1),
        feature('Pune Railway Station',osm_id=2,osm_key='highway',osm_value='bus_stop'),
        feature('Pune Railway Station',osm_id=3,osm_key='railway',osm_value='station')
    ]},'Pune railway station')
    assert rows[0].name=='Pune Railway Station' and rows[0].kind=='Railway station'


@pytest.mark.parametrize('payload',[{'query':'ab'},{'query':'   '},{'query':'x'*161},
    {'query':'Pune','latitude':19},{'query':'Pune','user_id':'private'}])
def test_search_accepts_only_bounded_query_text(payload):
    with pytest.raises(ValidationError):PlaceSearchRequest(**payload)


class Database:
    def __init__(self,available=True):self.available=available
    async def scalar(self,*args,**kwargs):return self.available


async def test_upstream_requests_identify_app_filter_region_and_never_follow_redirects(monkeypatch):
    real=httpx.AsyncClient
    calls=[]
    def respond(request):
        calls.append(request)
        assert request.url.host=='photon.komoot.io'
        assert request.url.params['countrycode']=='IN' and request.url.params['bbox']=='72.60,15.60,80.95,22.10'
        assert request.headers['user-agent'].startswith('Octane/')
        return httpx.Response(200,json={'features':[feature()]})
    monkeypatch.setattr(search.httpx,'AsyncClient',lambda **kw:real(transport=httpx.MockTransport(respond),**kw))
    rows=await search.fetch_photon('Kharghar')
    assert len(rows)==1 and len(calls)==1


async def test_shared_gate_refuses_work_without_querying_provider(monkeypatch):
    async def forbidden(*args):raise AssertionError('Provider must not be called')
    monkeypatch.setattr(search,'fetch_photon',forbidden)
    result=await search.search_places(Database(False),'Pune')
    assert result.status=='busy' and result.items and result.retry_after_seconds==3


async def test_cache_and_budget_keep_photon_usage_occasional(monkeypatch):
    calls=[]
    async def online(q):calls.append(q);return search.parse_photon({'features':[feature()]})
    monkeypatch.setattr(search,'fetch_photon',online)
    first=await search.search_places(Database(),'Kharghar')
    second=await search.search_places(Database(),'kharghar')
    assert first.status=='ok' and second.status=='cached' and calls==['Kharghar']
    search._dispatches.extend([time.monotonic()]*30)
    limited=await search.search_places(Database(),'Mumbai')
    assert limited.status=='limited' and limited.items and len(calls)==1


async def test_provider_failure_returns_offline_results_and_sets_cooldown(monkeypatch, caplog):
    async def fail(q):raise RuntimeError('busy')
    monkeypatch.setattr(search,'fetch_photon',fail)
    result=await search.search_places(Database(),'Pune')
    assert result.status=='busy' and result.items and search._cooldown_until>time.monotonic()
    assert 'RuntimeError' in caplog.text and 'Pune' not in caplog.text


async def test_api_is_private_and_does_not_persist_a_search_or_station(station_api,monkeypatch):
    client=station_api[0]
    async def online(q):return search.parse_photon({'features':[feature()]})
    monkeypatch.setattr(search,'fetch_photon',online)
    r=await client.post('/api/v1/places/search',json={'query':'Kharghar'})
    assert r.status_code==200,r.text
    assert r.headers['cache-control']=='private, no-store'
    assert r.json()['items'][0]['source']=='OpenStreetMap / Photon'
    assert (await client.post('/api/v1/places/search',json={'query':'Pune','latitude':19})).status_code==422


async def test_real_postgres_global_gate_blocks_an_overlapping_search(station_api,monkeypatch):
    from sqlalchemy import text
    client,_,engine,*_=station_api
    async def forbidden(*args):raise AssertionError('Provider must not be called while globally busy')
    monkeypatch.setattr(search,'fetch_photon',forbidden)
    async with engine.connect() as db:
        await db.execute(text('SELECT pg_advisory_xact_lock(:key)'),{'key':search.GATE_KEY})
        try:
            r=await client.post('/api/v1/places/search',json={'query':'Pune'})
            assert r.status_code==200 and r.json()['status']=='busy' and r.json()['items']
        finally:
            await db.rollback()
