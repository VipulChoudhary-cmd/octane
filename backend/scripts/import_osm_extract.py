"""Convert a verified regional Geofabrik PBF to a reusable Maharashtra snapshot.

Requires the osmium-tool executable on the operator's machine/container only.
The backend runtime needs no additional dependency. No database writes occur.
"""
import argparse
from datetime import datetime, timezone
import hashlib
import json
from pathlib import Path
import subprocess
import tempfile

from shapely.geometry import Point, shape
from app.services.osm_import import ATTRIBUTION, LICENSE_URL, OsmImportError, validate_response


def convert_features(features):
    boundaries = [f for f in features if f.get('properties',{}).get('ISO3166-2')=='IN-MH'
                  and f['properties'].get('admin_level')=='4']
    if len(boundaries)!=1:
        raise OsmImportError('Expected exactly one Maharashtra administrative boundary in the extract')
    boundary=shape(boundaries[0]['geometry'])
    if not boundary.is_valid or boundary.geom_type not in ('Polygon','MultiPolygon'):
        raise OsmImportError('Invalid Maharashtra boundary geometry')
    # Ensure the extract really contains the complete state, including Vidarbha.
    for lon,lat in [(72.88,19.08),(73.86,18.52),(79.09,21.15),(80.0,20.0),(74.24,16.70)]:
        if not boundary.covers(Point(lon,lat)):
            raise OsmImportError('Boundary does not cover expected Maharashtra regions')
    elements={}; outside=0
    for f in features:
        properties=f.get('properties',{})
        if properties.get('amenity') not in ('fuel','charging_station'):
            continue
        kind,osm_id=properties.get('@type'),properties.get('@id')
        if kind not in ('node','way','relation') or type(osm_id) is not int:
            raise OsmImportError('Missing stable OSM type/ID metadata')
        geometry=shape(f['geometry'])
        west,south,east,north=geometry.bounds
        lon,lat=(west+east)/2,(south+north)/2
        if not boundary.covers(Point(lon,lat)):
            outside+=1; continue
        tags={k:str(v) for k,v in properties.items() if not k.startswith('@')}
        element=dict(type=kind,id=osm_id,tags=tags,version=properties.get('@version'))
        stamp=properties.get('@timestamp')
        if isinstance(stamp,(int,float)):
            element['timestamp']=datetime.fromtimestamp(stamp,timezone.utc).isoformat()
        if kind=='node': element.update(lat=lat,lon=lon)
        else: element['center']=dict(lat=lat,lon=lon)
        identity=(kind,osm_id)
        if identity in elements and elements[identity]!=element:
            raise OsmImportError('Conflicting geometries for one OSM identity')
        elements[identity]=element
    return list(elements.values()), boundaries[0]['properties']['@id'], outside


def main():
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument('--input',type=Path,required=True)
    p.add_argument('--output',type=Path,required=True)
    p.add_argument('--source-url',required=True)
    p.add_argument('--expected-sha256',required=True)
    p.add_argument('--boundary',type=Path,help='Complete official OSM relation exported as GeoJSON, when regional boundary members are incomplete')
    args=p.parse_args()
    digest=hashlib.sha256()
    with args.input.open('rb') as f:
        for block in iter(lambda:f.read(1024*1024),b''): digest.update(block)
    if digest.hexdigest()!=args.expected_sha256.lower():
        p.error('Source SHA-256 does not match the reviewed download')
    with tempfile.TemporaryDirectory(prefix='octane-osm-',dir=args.input.resolve().parent) as folder:
        filtered=Path(folder)/'selected.pbf'; exported=Path(folder)/'selected.geojson'
        subprocess.run(['osmium','tags-filter',str(args.input),'nwr/amenity=fuel',
            'nwr/amenity=charging_station','r/ISO3166-2=IN-MH','-t','-o',str(filtered)],check=True)
        subprocess.run(['osmium','export',str(filtered),'-a','type,id,version,timestamp','-o',str(exported)],check=True)
        data=json.loads(exported.read_text(encoding='utf-8'))
        if args.boundary:
            state=json.loads(args.boundary.read_text(encoding='utf-8'))
            data['features']=[f for f in data['features'] if f.get('properties',{}).get('ISO3166-2')!='IN-MH']
            data['features'].extend(f for f in state['features'] if f.get('properties',{}).get('ISO3166-2')=='IN-MH')
        matches=[f for f in data['features'] if f.get('properties',{}).get('ISO3166-2')=='IN-MH']
        print('Extracted features:',len(data['features']),'state geometry features:',len(matches),
            'boundary metadata:',[(f['properties'].get('@id'),f['properties'].get('admin_level'),f['geometry']['type']) for f in matches],flush=True)
        elements,boundary_id,outside=convert_features(data['features'])
    metadata=dict(retrieved_at=datetime.now(timezone.utc).isoformat(),areas=['maharashtra'],
        source_url=args.source_url,source_sha256=digest.hexdigest(),boundary_relation_id=boundary_id,
        method='Geofabrik PBF; administrative polygon covers node/bounding-box centre',
        outside_state_features_omitted=outside,attribution=ATTRIBUTION,license=LICENSE_URL)
    if args.boundary:
        metadata['boundary_geojson_sha256']=hashlib.sha256(args.boundary.read_bytes()).hexdigest()
    result=dict(elements=elements+[dict(type='count',tags=dict(total=str(len(elements))))],octane_retrieval=metadata)
    validate_response(result,require_count=True)
    args.output.parent.mkdir(parents=True,exist_ok=True)
    args.output.write_text(json.dumps(result,ensure_ascii=False,indent=2)+'\n',encoding='utf-8')
    print(json.dumps(dict(snapshot=str(args.output),state_features=len(elements),boundary_relation_id=boundary_id,
        outside_state_omitted=outside)))


if __name__=='__main__':
    main()
