"""Versioned, attributed directory snapshots; no runtime third-party API calls."""
from functools import lru_cache
import gzip
import json
from pathlib import Path
import uuid


@lru_cache(maxsize=1)
def excluded_ids():
    path=Path(__file__).resolve().parents[1]/'reference_data/excluded_ev_ids.json'
    ids=json.loads(path.read_text(encoding='utf-8')) if path.exists() else []
    return tuple(str(uuid.UUID(sid)) for sid in ids)


def public_directory_sql(alias):
    ids=','.join("'"+sid+"'::uuid" for sid in excluded_ids()) or 'NULL::uuid'
    return 'true' if not excluded_ids() else f'{alias}.id NOT IN ({ids})'


@lru_cache(maxsize=1)
def directory():
    path=Path(__file__).resolve().parents[1]/'reference_data/ev_directory.json.gz'
    if not path.exists(): return {}
    with gzip.open(path,'rb') as stream: raw=stream.read(10_000_001)
    if len(raw)>10_000_000: raise ValueError('EV reference snapshot exceeds bound')
    data=json.loads(raw)
    if data.get('version')!=1 or not isinstance(data.get('stations'),dict): raise ValueError('Invalid EV reference snapshot')
    if len(data['stations'])>20000: raise ValueError('EV reference snapshot exceeds station bound')
    for sid,entry in data['stations'].items():
        uuid.UUID(sid)
        if entry.get('id')!=sid or len(entry.get('records',[]))>32: raise ValueError('Invalid EV binding')
    return data['stations']


@lru_cache(maxsize=1)
def linked_ids():
    return tuple(sid for sid,entry in directory().items() if entry.get('existing'))


def merge_connectors(connectors):
    groups={}
    for connector in connectors:
        key=(connector['code'],connector.get('output_kw'))
        entry=groups.setdefault(key,dict(code=connector['code'],label=connector['label'],
            output_kw=connector.get('output_kw'),counts=set()))
        if connector.get('count') is not None: entry['counts'].add(connector['count'])
    return [dict(code=v['code'],label=v['label'],output_kw=v['output_kw'],
        count=next(iter(v['counts'])) if len(v['counts'])==1 else None) for v in groups.values()]


@lru_cache(maxsize=1)
def metadata():
    result={}
    for sid,entry in directory().items():
        records=entry['records']; attrs=[]
        for record in records:
            attribution={k:record[k] for k in ('attribution','source_url','license','license_url')}
            if attribution not in attrs: attrs.append(attribution)
        def single(key):
            values={r.get(key) for r in records if r.get(key)}
            return next(iter(values)) if len(values)==1 else None
        result[sid]=dict(connectors=merge_connectors([c for r in records for c in r['connectors']]),
            access=single('access'),network=single('network'),pricing=single('pricing'),
            snapshot_date=max(r['snapshot_date'] for r in records),
            source_updated_at=max((r['source_updated_at'] for r in records if r.get('source_updated_at')),default=None),
            listed_by=sorted({name for r in records for name in r['listed_by']}),attributions=attrs,
            source=' + '.join(dict.fromkeys('EV Charge India' if r['provider']=='EV_INDIA' else 'Open Charge Map' for r in records)))
    return result
