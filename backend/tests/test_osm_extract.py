"""Synthetic bulk-extract conversion: state boundary and stable provenance."""
import pytest
from scripts.import_osm_extract import convert_features
from app.services.osm_import import OsmImportError


def boundary():
    return dict(type='Feature',properties={'ISO3166-2':'IN-MH','admin_level':'4','@id':999},
        geometry=dict(type='Polygon',coordinates=[[[72.6,15.6],[80.95,15.6],[80.95,22.1],[72.6,22.1],[72.6,15.6]]]))


def station(lon=73,lat=19,**props):
    return dict(type='Feature',geometry=dict(type='Point',coordinates=[lon,lat]),
        properties={'@type':'node','@id':1,'@version':3,'@timestamp':1797638400,'amenity':'fuel',**props})


def test_bulk_extract_excludes_neighbor_states_and_keeps_stable_identity():
    rows,rid,outside=convert_features([boundary(),station(),station(lon=72.5,lat=23,**{'@id':2}),
        station(**{'@id':3,'amenity':'school'})])
    assert len(rows)==1 and rid==999 and outside==1
    assert rows[0]['type']=='node' and rows[0]['id']==1 and rows[0]['version']==3
    assert rows[0]['timestamp']=='2026-12-19T00:00:00+00:00'
    assert not any(k.startswith('@') for k in rows[0]['tags'])


def test_bulk_way_uses_bbox_center_and_deduplicates_same_export_geometry():
    feature=station(**{'@type':'way'})
    feature['geometry']=dict(type='LineString',coordinates=[[73,19],[73.02,19.02]])
    rows,_,_=convert_features([boundary(),feature,feature])
    assert rows[0]['center']==pytest.approx(dict(lat=19.01,lon=73.01))
    assert 'lat' not in rows[0]
    assert len(rows)==1


def test_bulk_extract_rejects_missing_boundary_and_identity_conflicts():
    with pytest.raises(OsmImportError,match='exactly one'):
        convert_features([station()])
    with pytest.raises(OsmImportError,match='Conflicting'):
        convert_features([boundary(),station(),station(lon=74)])
    with pytest.raises(OsmImportError,match='stable'):
        convert_features([boundary(),station(**{'@type':'unknown'})])
