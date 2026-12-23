"""Build offline OSM street/landmark suggestions from an osmium GeoJSON export.

Export a free Geofabrik regional PBF with osmium tags-filter nwr/name
nwr/name:en nwr/addr:street, then osmium export -a type,id. No geocoder calls.
Keep OSM data separate from the independently licensed GeoNames database.
"""
import argparse
from datetime import datetime, timezone
import gzip
import hashlib
import json
import math
from pathlib import Path
from shapely.geometry import Point, shape
from shapely.prepared import prep

root = Path(__file__).resolve().parents[2]
p = argparse.ArgumentParser(description=__doc__)
p.add_argument('--input', type=Path, required=True)
p.add_argument('--boundary', type=Path, required=True)
p.add_argument('--pbf', type=Path, required=True)
args = p.parse_args()
boundaries = json.loads(args.boundary.read_text(encoding='utf-8'))['features']
state = [f for f in boundaries if f['properties'].get('ISO3166-2') == 'IN-MH']
assert len(state) == 1
polygon = shape(state[0]['geometry'])
assert polygon.is_valid and polygon.covers(Point(79.09, 21.15))
boundary = prep(polygon)
towns = [r for r in json.loads((root/'mobile/assets/places/maharashtra.json').read_text(encoding='utf-8'))['items'] if r[7] >= 20000]
items = []
seen = set()

def label(s, maximum=160):
    return ' '.join(''.join(c for c in str(s) if c.isprintable()).split())[:maximum]

for f in json.loads(args.input.read_text(encoding='utf-8'))['features']:
    t = f.get('properties', {})
    if t.get('boundary') or t.get('type') in {'route', 'route_master', 'multipolygon'} and t.get('boundary'):
        continue
    geom = shape(f['geometry'])
    if geom.is_empty:
        continue
    # A representative point is on a polygon; line midpoints follow the street.
    pt = geom.interpolate(.5, normalized=True) if geom.geom_type == 'LineString' else geom.representative_point()
    lon, lat = pt.x, pt.y
    if not (15.6 <= lat <= 22.1 and 72.6 <= lon <= 80.95 and boundary.covers(pt)):
        continue
    street = label(t.get('addr:street', ''))
    number = label(t.get('addr:housenumber', ''), 30)
    name = label(t.get('name:en') or t.get('name') or (' '.join(s for s in [number, street] if s)))
    if not name or t.get('@type') not in {'node', 'way', 'relation'}:
        continue
    kind = ('Railway station' if t.get('railway') in {'station', 'halt', 'stop'} else
            'Street' if t.get('highway') and t.get('@type') == 'way' else
            'Bus stop' if t.get('highway') == 'bus_stop' or t.get('amenity') == 'bus_station' else
            'Airport' if t.get('aeroway') == 'aerodrome' else
            'Locality' if t.get('place') else
            'Address' if number and street and not t.get('name') else 'Landmark')
    key = (name.casefold(), kind, round(lat, 3), round(lon, 3))
    if key in seen:
        continue
    seen.add(key)
    city = label(t.get('addr:city') or t.get('addr:suburb') or '')
    # Add a labelled nearby town only within 25 km; this is context, not an address.
    nearby = ''
    if not city and towns:
        town = min(towns, key=lambda r: (r[4]-lat)**2 + ((r[5]-lon)*math.cos(math.radians(lat)))**2)
        distance = 111 * math.sqrt((town[4]-lat)**2 + ((town[5]-lon)*math.cos(math.radians(lat)))**2)
        if distance <= 25:
            nearby = 'near ' + town[1]
    context = ', '.join(dict.fromkeys(s for s in [street if street != name else '', city or nearby, label(t.get('addr:postcode', ''), 10)] if s))[:240]
    aliases = [label(t.get(k, '')) for k in ['name', 'name:mr', 'name:hi', 'alt_name', 'official_name', 'short_name']]
    if kind == 'Railway station':
        aliases += [name+' railway station', name.replace('Junction', '').strip()+' railway station', 'railway station']
    aliases = list(dict.fromkeys(s for s in aliases if s and s != name))[:10]
    priority = 9000 if kind == 'Railway station' else 8000 if kind == 'Airport' else 5000 if kind == 'Street' else 1000
    items.append([f"osm:{t['@type'][0]}:{t['@id']}", name, aliases, context, round(lat, 6), round(lon, 6), kind, priority])

items.sort(key=lambda r: (-r[7], r[1], r[0]))
payload = dict(version=1, snapshot_date='2026-12-19', built_at=datetime.now(timezone.utc).isoformat(),
    attribution='© OpenStreetMap contributors; regional extract by Geofabrik', license='ODbL 1.0',
    license_url='https://opendatacommons.org/licenses/odbl/1-0/',
    source_url='https://download.geofabrik.de/asia/india/western-zone.html',
    changes='Named streets, landmarks and mapped addresses within the complete Maharashtra boundary; shortened aliases, representative points and deduplication. Nearby town labels are approximate context.',
    source_sha256={str(path.name):hashlib.sha256(path.read_bytes()).hexdigest() for path in [args.pbf, args.boundary, args.input]},
    columns=['id','name','aliases','context','latitude','longitude','kind','rank'],items=items)
raw = (json.dumps(payload, ensure_ascii=False, separators=(',', ':'))+'\n').encode('utf-8')
(root/'mobile/assets/places/maharashtra_osm.json').write_bytes(raw)
(root/'backend/app/reference_data/maharashtra_osm_places.json.gz').write_bytes(gzip.compress(raw, mtime=0))
print(json.dumps(dict(places=len(items), bytes=len(raw), sha256=hashlib.sha256(raw).hexdigest(),
    pune_station=[r[:2] for r in items if 'pune' in r[1].casefold() and r[6]=='Railway station']),ensure_ascii=False))
