"""Facilities require explicit OSM tags; missing/negative/ambiguous is unknown.

Read only on the station details endpoint, never on statewide map queries.
No proximity matching: a nearby toilet or air pump is not necessarily on site.
"""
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
