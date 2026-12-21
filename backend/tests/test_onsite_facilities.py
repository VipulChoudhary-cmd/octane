from datetime import datetime, timezone
import uuid

from shapely.geometry import box, mapping, Point
from sqlalchemy import text

from app.models import OsmStationSource
from app.services import station_facilities as facilities
from scripts.audit_onsite_facilities import audit, facility_tags
from .test_station_contributions import station_api, payload


def site(osm_id=1, geometry=None):
    return dict(type='Feature', geometry=mapping(geometry if geometry is not None else box(0, 0, 2, 2)),
        properties={'@type': 'way', '@id': osm_id, '@version': 1, 'amenity': 'fuel'})


def amenity(point, **properties):
    return dict(type='Feature', geometry=mapping(point),
        properties={'@type': 'node', '@id': 11, '@version': 2, 'amenity': 'toilets', **properties})


def source(**changes):
    return dict(element_type='way', element_id=1, version=1, station_id='synthetic-station',
                tags={'amenity': 'fuel'}) | changes


def test_only_unique_strict_containment_and_matching_station_revision():
    boundary = box(-5, -5, 10, 10)
    result = audit([site(), amenity(Point(1, 1))], [source()], boundary)
    assert result['candidate_new_stations'] == 1
    assert result['candidate_matches'][0]['facilities'][0]['code'] == 'toilets'
    assert audit([site(), amenity(Point(2.01, 1))], [source()], boundary)['candidate_matches'] == []
    assert audit([site(), amenity(Point(2, 1))], [source()], boundary)['candidate_matches'] == []
    assert audit([site(), amenity(Point(1, 1))], [source(version=2)], boundary)['candidate_matches'] == []
    ambiguous = audit([site(), site(2), amenity(Point(1, 1))], [source()], boundary)
    assert ambiguous['candidate_matches'] == [] and len(ambiguous['ambiguous']) == 1
    assert audit([site(), amenity(Point(1, 1))], [], boundary)['candidate_matches'] == []


def test_private_disused_and_negative_facilities_are_not_promoted():
    assert not facility_tags({'amenity': 'toilets', 'access': 'private'})
    assert not facility_tags({'amenity': 'toilets', 'disused': 'yes'})
    assert facility_tags({'amenity': 'toilets', 'wheelchair': 'yes', 'fee': 'yes'}) == {
        'toilets': 'yes', 'toilets:wheelchair': 'yes', 'toilets:fee': 'yes'}
    result = audit([site(), amenity(Point(1, 1))], [source(tags={'toilets': 'no'})], box(-5, -5, 10, 10))
    assert result['candidate_matches'] == []


def test_projection_uses_exact_identity_version_and_preserves_negative_tags(monkeypatch):
    monkeypatch.setattr(facilities, 'onsite_evidence', lambda: {('way', 1, 1): [{'toilets': 'yes'}]})
    assert [f.code for f in facilities.facilities_for_sources([source()])] == ['toilets']
    assert facilities.facilities_for_sources([source(version=2)]) == []
    assert facilities.facilities_for_sources([source(element_id=2)]) == []
    assert facilities.facilities_for_sources([source(tags={'toilets': 'no'})]) == []


def test_committed_evidence_has_unique_amenity_associations():
    import json
    from pathlib import Path
    data = json.loads((Path(facilities.__file__).resolve().parents[1] / 'reference_data/onsite_facilities.json').read_text())
    assert len(data['records']) == 13
    assert len({tuple(r['amenity_osm']) for r in data['records']}) == 13
    assert all(r['station_version'] > 0 and r['amenity_version'] > 0 for r in data['records'])
    assert len(facilities.onsite_evidence()) == 7


async def test_details_serve_extra_facilities_without_client_changes_and_invalidate_stale_evidence(station_api, monkeypatch):
    client, headers, engine, sessions, *_ = station_api
    created = await client.post('/api/v1/stations', headers=headers, json=payload())
    station_id = created.json()['id']
    osm_id = uuid.uuid4().int % 1000000000000
    monkeypatch.setattr(facilities, 'onsite_evidence', lambda: {('way', osm_id, 1): [{'atm': 'yes'}]})
    try:
        async with sessions() as db:
            db.add(OsmStationSource(element_type='way', element_id=osm_id,
                station_id=uuid.UUID(station_id), version=1, imported_at=datetime.now(timezone.utc),
                tags={'compressed_air': 'yes'}))
            await db.commit()
        response = await client.get(f'/api/v1/stations/{station_id}')
        assert response.status_code == 200, response.text
        assert len(response.json()['facilities']) == 8
        assert [f['code'] for f in response.json()['facilities']
                if f['availability'] == 'MAPPED_AVAILABLE'] == ['air_filling', 'atm']
        assert 'station_osm' not in response.text and 'amenity_osm' not in response.text
        async with engine.begin() as db:
            await db.execute(text('UPDATE osm_station_sources SET version=2 WHERE element_type=\'way\' AND element_id=:id'), {'id': osm_id})
        response = await client.get(f'/api/v1/stations/{station_id}')
        assert [f['code'] for f in response.json()['facilities']
                if f['availability'] == 'MAPPED_AVAILABLE'] == ['air_filling']
        assert next(f for f in response.json()['facilities'] if f['code'] == 'atm')['details'] == 'Not confirmed'
    finally:
        async with engine.begin() as db:
            await db.execute(text('DELETE FROM osm_station_sources WHERE element_type=\'way\' AND element_id=:id'), {'id': osm_id})
