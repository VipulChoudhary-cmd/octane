"""Bounded OSM connector metadata and a shared server-side EV classification.

Mapping establishes neither live availability, compatibility nor booking slots.
"""
import re
from app.services.external_ev import linked_ids, metadata, merge_connectors

CONNECTORS = {
    'type2_combo': 'CCS2', 'type2': 'Type 2', 'type2_cable': 'Type 2 (cable)',
    'chademo': 'CHAdeMO', 'type1': 'Type 1', 'type1_cable': 'Type 1 (cable)',
    'type1_combo': 'CCS1', 'gb_dc': 'GB/T DC', 'gb_ac': 'GB/T AC',
    'tesla_supercharger': 'Tesla Supercharger', 'tesla_destination': 'Tesla destination',
    'nacs': 'NACS', 'type3a': 'Type 3A', 'type3c': 'Type 3C',
    'schuko': 'Schuko', 'typee': 'Type E', 'typef': 'Type F',
    'typeg': 'Type G', 'typed': 'Type D', 'typem': 'Type M',
    'iec60309': 'IEC 60309', 'iec60309_single_16a': 'IEC 60309 single phase 16A',
    'iec60309_single_32a': 'IEC 60309 single phase 32A',
    'iec60309_red_16a': 'IEC 60309 three phase 16A',
    'iec60309_red_32a': 'IEC 60309 three phase 32A',
}


def positive(value):
    return isinstance(value, str) and (value.strip().lower() == 'yes' or
        bool(re.fullmatch(r'0*[1-9][0-9]*', value.strip())))


def ev_sql(alias):
    # Only internal constant SQL aliases are supplied; no user text enters SQL.
    keys = ','.join("'socket:" + key + "'" for key in CONNECTORS)
    linked=','.join("'"+sid+"'::uuid" for sid in linked_ids()) or 'NULL::uuid'
    return f"""({alias}.source IN ('EV_INDIA','OCM') OR {alias}.id IN ({linked}) OR EXISTS (SELECT 1 FROM osm_station_sources evs
      WHERE evs.station_id={alias}.id AND (evs.tags->>'amenity'='charging_station'
      OR EXISTS (SELECT 1 FROM jsonb_each_text(evs.tags) kv
        WHERE kv.key IN ({keys}) AND (lower(trim(kv.value))='yes' OR trim(kv.value) ~ '^0*[1-9][0-9]*$'))))
      OR EXISTS (SELECT 1 FROM station_fuel_types evo JOIN fuel_types evf ON evf.id=evo.fuel_type_id
        WHERE evo.station_id={alias}.id AND evo.is_available_product AND evf.is_active AND evf.category='ELECTRIC'))"""


def clean(value, maximum=160):
    return ' '.join(''.join(c for c in value if c.isprintable()).split())[:maximum] if isinstance(value, str) else None


def output_kw(value):
    if not isinstance(value, str): return None
    match = re.fullmatch(r'\s*(\d+(?:[.,]\d+)?)\s*(kW|W)\s*', value, re.I)
    if not match: return None
    result = float(match[1].replace(',', '.')) / (1000 if match[2].lower() == 'w' else 1)
    return result if 0 < result <= 2000 else None


def charging_metadata(sources, electric=False, station_id=None):
    external=metadata().get(str(station_id)) if station_id is not None else None
    tags = [source.tags if hasattr(source, 'tags') else source['tags'] for source in sources]
    is_ev = bool(external) or electric or any(t.get('amenity') == 'charging_station' or
        any(positive(t.get('socket:'+key)) for key in CONNECTORS) for t in tags)
    if not is_ev: return dict(is_ev=False, charging=None)
    connectors = []
    for key, label in CONNECTORS.items():
        values = [t.get('socket:'+key, '').strip().lower() for t in tags]
        if any(v in {'no', '0', 'false'} for v in values) or not any(positive(v) for v in values): continue
        counts = {int(v) for v in values if re.fullmatch(r'[0-9]{1,5}',v) and 0 < int(v) <= 10000}
        outputs = {output_kw(t.get('socket:'+key+':output')) for t in tags} - {None}
        connectors.append(dict(code=key, label=label, count=next(iter(counts)) if len(counts)==1 else None,
            output_kw=next(iter(outputs)) if len(outputs)==1 else None))
    def single(key):
        values = {clean(t.get(key)) for t in tags} - {None, ''}
        return next(iter(values)) if len(values)==1 else None
    charging=dict(connectors=connectors, opening_hours=single('opening_hours'),access=single('access'),
        fee=single('fee'),network=single('network'),source='OpenStreetMap' if sources else None)
    if external:
        charging.update({k:v for k,v in external.items() if k not in {'connectors','access','network','source'}})
        charging['connectors']=merge_connectors(connectors+external['connectors'])
        for key in ('access','network'):
            charging[key]=charging.get(key) or external.get(key)
        charging['source']=external['source']+(' + OpenStreetMap' if sources else '')
        if sources:
            charging['attributions']=[*charging['attributions'],dict(attribution='© OpenStreetMap contributors',
                source_url='https://www.openstreetmap.org/copyright',license='ODbL 1.0',license_url='https://opendatacommons.org/licenses/odbl/1-0/')]
    return dict(is_ev=True,charging=charging)
