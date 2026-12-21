"""Facilities require explicit OSM tags; missing/negative/ambiguous is unknown.

Read only on the station details endpoint, never on statewide map queries.
Separate amenities require reviewed containment evidence, never proximity alone.
"""
from functools import lru_cache
import json
from pathlib import Path

from app.schemas.facility import StationFacility

FACILITY_TAG_KEYS = frozenset({
    'wheelchair', 'compressed_air', 'toilets', 'toilets:wheelchair',
    'drinking_water', 'car_wash', 'shop', 'atm',
    *(f'{key}:{suffix}' for key in ('compressed_air', 'toilets', 'drinking_water',
                                    'car_wash', 'shop', 'atm')
      for suffix in ('access', 'fee')),
})

RULES = (
    ('wheelchair', 'wheelchair', 'Wheelchair accessible', {'yes', 'limited'}),
    ('air_filling', 'compressed_air', 'Air filling', {'yes'}),
    ('toilets', 'toilets', 'Toilets', {'yes'}),
    ('accessible_toilets', 'toilets:wheelchair', 'Wheelchair-accessible toilets', {'yes'}),
    ('drinking_water', 'drinking_water', 'Drinking water', {'yes'}),
    ('car_wash', 'car_wash', 'Car wash', {'yes'}),
    ('convenience_store', 'shop', 'Convenience shop', {'convenience', 'kiosk'}),
    ('atm', 'atm', 'ATM', {'yes'}),
)


@lru_cache(maxsize=1)
def onsite_evidence():
    """Small reviewed offline snapshot, indexed by station OSM identity/version."""
    data = json.loads((Path(__file__).resolve().parents[1]
                       / 'reference_data/onsite_facilities.json').read_text(encoding='utf-8'))
    result = {}
    for entry in data['records']:
        key = (*entry['station_osm'], entry['station_version'])
        result.setdefault(key, []).append(entry['facility_tags'])
    return result


def facilities_for_sources(sources: list[dict]) -> list[StationFacility]:
    tags = [source['tags'] for source in sources]
    evidence = onsite_evidence()
    for source in sources:
        # A later station revision invalidates an old polygon association.
        key = (source['element_type'], source['element_id'], source.get('version'))
        tags.extend(evidence.get(key, []))
    return facilities_from_tags(tags)


def facility_checklist_for_sources(sources: list[dict]) -> list[StationFacility]:
    """Show every facility category without manufacturing availability evidence.

    Labels/details are understood by the already-installed facilities client.
    Unknown includes absent, negative, conflicting and restricted source data:
    none of these confirms that a visitor can use the facility.
    """
    mapped = {facility.code: facility for facility in facilities_for_sources(sources)}
    return [mapped[code] if code in mapped else StationFacility(
        code=code, label='Wheelchair access' if code == 'wheelchair' else label,
        details='Not confirmed', source=None, availability='UNKNOWN')
        for code, _, label, _ in RULES]


def facilities_from_tags(sources: list[dict]) -> list[StationFacility]:
    sources = [{k: v.strip().casefold() for k, v in tags.items() if isinstance(v, str)}
               for tags in sources if isinstance(tags, dict)]
    result = []
    for code, key, label, positive in RULES:
        values = {tags.get(key) for tags in sources}
        # Conflicting negative data wins over an affirmative from another source.
        if values.intersection({'no', 'false', '0'}) or not values.intersection(positive):
            continue
        prefix = 'toilets' if code == 'accessible_toilets' else key
        access = {tags.get(f'{prefix}:access') for tags in sources}
        site_access = {tags.get('access') for tags in sources}
        if access.intersection({'no', 'private'}) or site_access.intersection({'no', 'private'}):
            continue
        if code == 'accessible_toilets' and not any(f.code == 'toilets' for f in result):
            continue
        details = []
        if code == 'wheelchair' and 'limited' in values:
            label = 'Limited wheelchair access'
        if 'customers' in access or 'customers' in site_access:
            details.append('Customers only')
        if any(tags.get(f'{prefix}:fee') == 'yes' for tags in sources):
            details.append('Fee applies')
        result.append(StationFacility(code=code, label=label,
                                      details=' · '.join(details) or None))
    return result
