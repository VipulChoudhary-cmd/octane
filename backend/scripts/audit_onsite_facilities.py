"""Audit separate OSM amenities inside mapped fuel-station polygons, offline.

Read-only: does not import data or manufacture a target coverage count.
"""
import argparse
from collections import Counter, defaultdict
import hashlib
import json
from pathlib import Path
import subprocess

from shapely.geometry import shape
from shapely.strtree import STRtree

from app.services.station_facilities import facilities_from_tags

EXPECTED_SHA256 = 'b786e5f81a87aa7f45e67670b793b91b37f4e7fd600d54b078320116a2c61994'
AMENITIES = {'compressed_air': 'compressed_air', 'toilets': 'toilets',
             'drinking_water': 'drinking_water', 'car_wash': 'car_wash', 'atm': 'atm'}


def facility_tags(properties):
    amenity = properties.get('amenity')
    key = AMENITIES.get(amenity)
    if key:
        tags = {key: 'yes'}
        for suffix in ('access', 'fee'):
            if suffix in properties:
                tags[f'{key}:{suffix}'] = properties[suffix]
        if amenity == 'toilets' and properties.get('wheelchair') == 'yes':
            tags['toilets:wheelchair'] = 'yes'
    elif properties.get('shop') in {'convenience', 'kiosk'}:
        tags = {'shop': properties['shop']}
        for suffix in ('access', 'fee'):
            if suffix in properties:
                tags[f'shop:{suffix}'] = properties[suffix]
    else:
        return {}
    # A recorded non-operational or restricted feature is not an available amenity.
    if any(properties.get(k) == 'yes' for k in ('disused', 'abandoned', 'construction')):
        return {}
    if properties.get('access') in {'no', 'private'}:
        return {}
    return tags


def audit(features, sources, boundary):
    linked = {(s['element_type'], s['element_id']): s for s in sources}
    sites, amenities = [], []
    for feature in features:
        props = feature.get('properties', {})
        geometry = shape(feature['geometry'])
        if geometry.is_empty or not geometry.is_valid or not boundary.covers(geometry):
            continue
        identity = (props.get('@type'), props.get('@id'))
        if props.get('amenity') in {'fuel', 'charging_station'}:
            if geometry.geom_type in {'Polygon', 'MultiPolygon'}:
                sites.append((identity, geometry, props))
        elif facility_tags(props):
            amenities.append((identity, geometry, props))
    tree = STRtree([s[1] for s in sites])
    matches, ambiguous = [], []
    for identity, geometry, props in amenities:
        indexes = [int(i) for i in tree.query(geometry)
                   if sites[int(i)][1].contains(geometry)]
        if len(indexes) > 1:
            ambiguous.append(dict(identity=identity, containing_sites=[sites[i][0] for i in indexes]))
            continue
        if not indexes:
            continue
        site_identity, _, site_props = sites[indexes[0]]
        source = linked.get(site_identity)
        if not source:
            continue
        # Association requires the same station geometry revision as its DB source.
        if source['version'] != site_props.get('@version'):
            continue
        tags = facility_tags(props)
        current = {f.code for f in facilities_from_tags([source['tags']])}
        combined = facilities_from_tags([source['tags'], tags])
        additions = [f.model_dump() for f in combined if f.code not in current]
        if additions:
            matches.append(dict(station_id=source['station_id'], station_osm=list(site_identity),
                station_version=source['version'], amenity_osm=list(identity),
                amenity_version=props.get('@version'), facility_tags=tags,
                facilities=additions, method='strict containment in one same-revision station polygon'))
    baseline = defaultdict(list)
    for source in sources:
        baseline[source['station_id']].append(source['tags'])
    current = {station for station, tags in baseline.items() if facilities_from_tags(tags)}
    added_stations = {m['station_id'] for m in matches} - current
    return dict(mapped_sources=len(sources), station_polygons=len(sites), separate_amenities=len(amenities),
        current_stations_with_facilities=len(current), candidate_matches=matches,
        candidate_new_stations=len(added_stations),
        potential_total_stations_with_facilities=len(current | {m['station_id'] for m in matches}),
        ambiguous=ambiguous, facility_counts=dict(Counter(f['code'] for m in matches for f in m['facilities'])))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--input', type=Path, required=True)
    parser.add_argument('--sources', type=Path, required=True)
    parser.add_argument('--boundary', type=Path, required=True)
    parser.add_argument('--output', type=Path, required=True)
    args = parser.parse_args()
    digest = hashlib.sha256()
    with args.input.open('rb') as stream:
        for block in iter(lambda: stream.read(1024*1024), b''):
            digest.update(block)
    if digest.hexdigest() != EXPECTED_SHA256:
        parser.error('Regional source differs from the verified snapshot')
    args.output.parent.mkdir(parents=True, exist_ok=True)
    filtered = args.output.with_suffix('.pbf')
    exported = args.output.with_suffix('.geojson')
    subprocess.run(['osmium', 'tags-filter', str(args.input), 'nwr/amenity=fuel',
        'nwr/amenity=charging_station', *(f'nwr/amenity={a}' for a in AMENITIES),
        'nwr/shop=convenience', 'nwr/shop=kiosk', '-t', '--overwrite', '-o', str(filtered)], check=True)
    subprocess.run(['osmium', 'export', str(filtered), '-a', 'type,id,version,timestamp',
        '--overwrite', '-o', str(exported)], check=True)
    features = json.loads(exported.read_text(encoding='utf-8'))['features']
    boundaries = [f for f in json.loads(args.boundary.read_text(encoding='utf-8'))['features']
                  if f.get('properties', {}).get('ISO3166-2') == 'IN-MH']
    if len(boundaries) != 1:
        parser.error('Expected one complete Maharashtra boundary')
    result = audit(features, json.loads(args.sources.read_text(encoding='utf-8'))['sources'],
                   shape(boundaries[0]['geometry']))
    result['regional_source_sha256'] = digest.hexdigest()
    args.output.write_text(json.dumps(result, indent=2)+'\n', encoding='utf-8')
    print(json.dumps({k: v for k, v in result.items() if k not in {'candidate_matches', 'ambiguous'}}))


if __name__ == '__main__':
    main()
