from datetime import datetime, timezone
import uuid

import pytest
from sqlalchemy import text

from app.models import OsmStationSource
from app.services.osm_import import normalize_element
from app.services.station_facilities import facilities_from_tags
from scripts.enrich_station_facilities import prepare_updates, transaction
from .test_station_contributions import station_api, payload


def test_only_explicit_facilities_and_no_raw_source_fields():
    result = facilities_from_tags([dict(wheelchair='yes', compressed_air='yes', toilets='yes',
                                      shop='convenience', atm='ICICI', car_wash='no',
                                      drinking_water='unknown', name='Private unrelated text')])
    assert [f.code for f in result] == ['wheelchair', 'air_filling', 'toilets', 'convenience_store']
    assert all(f.source == 'OpenStreetMap' for f in result)
    assert 'Private unrelated text' not in str(result)
    assert facilities_from_tags([{}, dict(wheelchair='no', compressed_air='unknown', shop='yes')]) == []


def test_access_fee_limited_access_and_conflicts_are_conservative():
    result = facilities_from_tags([{'wheelchair': 'limited', 'compressed_air': 'yes',
        'compressed_air:fee': 'yes', 'compressed_air:access': 'customers',
        'toilets': 'yes', 'toilets:wheelchair': 'yes', 'toilets:access': 'private'}])
    assert [f.code for f in result] == ['wheelchair', 'air_filling']
    assert result[0].label == 'Limited wheelchair access'
    assert result[1].details == 'Customers only · Fee applies'
    assert facilities_from_tags([{'wheelchair': 'yes'}, {'wheelchair': 'no'}]) == []
    assert facilities_from_tags([{'toilets:wheelchair': 'yes'}]) == []
    assert facilities_from_tags([{'compressed_air': 'yes', 'access': 'private'}]) == []


def test_import_preserves_only_supported_facility_tags():
    candidate = normalize_element(dict(type='node', id=42, lat=19.03, lon=73.01, tags={
        'amenity': 'fuel', 'wheelchair': 'yes', 'compressed_air': 'no', 'toilets': 'yes',
        'toilets:access': 'customers', 'toilets:fee': 'yes', 'editor': 'not public'}), {})
    assert candidate.tags['wheelchair'] == 'yes'
    assert candidate.tags['compressed_air'] == 'no'
    assert candidate.tags['toilets:fee'] == 'yes'
    assert 'editor' not in candidate.tags


def test_backfill_matches_revision_is_additive_and_replay_is_empty():
    element = dict(type='node', id=42, version=2, timestamp='2026-12-01T00:00:00Z',
                   tags={'amenity': 'fuel', 'compressed_air': 'yes'})
    source = dict(element_type='node', element_id=42, station_id=str(uuid.uuid4()),
                  version=2, modified_at='2026-12-01T00:00:00+00:00', tags={'amenity': 'fuel'})
    updates, skipped = prepare_updates([element], [source])
    assert not skipped and updates[0]['additions'] == {'compressed_air': 'yes'}
    assert 's.tags=p.tags' in transaction(updates, 'octane')
    updated = source | dict(tags=source['tags'] | updates[0]['additions'])
    assert prepare_updates([element], [updated]) == ([], [])
    assert prepare_updates([element], [source | dict(version=3)])[0] == []
    assert prepare_updates([element], [source | dict(tags={'compressed_air': 'no'})])[0] == []


async def test_details_facilities_are_indexed_station_specific_and_not_in_map(station_api):
    client, headers, engine, sessions, *_ = station_api
    response = await client.post('/api/v1/stations', headers=headers, json=payload())
    station_id = response.json()['id']
    endpoint = f'/api/v1/stations/{station_id}'
    assert (await client.get(endpoint)).json()['facilities'] == []
    source_id = uuid.uuid4().int % 1000000000000
    try:
        async with sessions() as db:
            db.add(OsmStationSource(element_type='node', element_id=source_id,
                station_id=uuid.UUID(station_id), version=1, imported_at=datetime.now(timezone.utc),
                tags={'compressed_air': 'yes', 'wheelchair': 'no', 'toilets': 'yes',
                      'toilets:access': 'customers', 'editor': 'must remain private'}))
            await db.commit()
        data = (await client.get(endpoint)).json()
        assert [f['code'] for f in data['facilities']] == ['air_filling', 'toilets']
        assert data['facilities'][1]['details'] == 'Customers only'
        assert 'must remain private' not in str(data)
        nearby = (await client.get('/api/v1/stations/nearby', params=dict(latitude=19.049, longitude=73.027))).json()
        assert all('facilities' not in s for s in nearby['stations'])
    finally:
        async with engine.begin() as db:
            await db.execute(text('DELETE FROM osm_station_sources WHERE element_type=\'node\' AND element_id=:id'), {'id': source_id})
