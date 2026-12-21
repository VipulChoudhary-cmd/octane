"""Normalize licensed directory snapshots and plan conservative, repeatable imports.

No network access or database writes. The caller supplies a reviewed public
station baseline and the complete Maharashtra polygon. Publish the derived
snapshot under ODbL, retaining OCM CC BY attribution where applicable.
"""
import argparse
from collections import Counter, defaultdict
from datetime import datetime, timezone
import gzip
import hashlib
import json
import math
from pathlib import Path
import re
import uuid

from shapely.geometry import Point, shape

ECI_URL='https://github.com/reclaimchennai/india-ev-charging-dataset'
ODBL='https://opendatacommons.org/licenses/odbl/1-0/'
OCM_URL='https://openchargemap.org'
CCBY='https://creativecommons.org/licenses/by/4.0/'
TYPE_MAP={'CCS2':('type2_combo','CCS2'),'Type2':('type2','Type 2'),
    'Type1':('type1','Type 1'),'CHAdeMO':('chademo','CHAdeMO'),
    '3-pin/15A':('indian_15a','Indian 3-pin / 15A'),
    'Bharat AC-001':('bharat_ac001','Bharat AC-001'),
    'GB/T':('gb_unspecified','GB/T (AC/DC not specified)'),
    'Type6':('type6','Type 6'), 'IEC-60309':('iec60309','IEC 60309')}


def clean(value, maximum=160):
    return ' '.join(''.join(c for c in value if c.isprintable()).split())[:maximum] if isinstance(value,str) else ''


def normalized(value):
    return re.sub(r'[\W_]+',' ',clean(value).casefold()).strip()


def number(value, maximum):
    return float(value) if type(value) in (float,int) and math.isfinite(value) and 0 < value <= maximum else None


def connector(kind, power, count):
    code,label=TYPE_MAP.get(kind,('unspecified','Unspecified connector'))
    return dict(code=code,label=label,output_kw=number(power,2000),
        count=count if type(count) is int and 0 < count <= 10000 else None)


def restricted_access(value):
    if isinstance(value,str):
        return bool(re.search(r'private|restrict|staff|visitor|customer|member|resident|permission',value,re.I))
    if isinstance(value,list):
        return any(code != 10 for code in value)
    return False


def restricted_site(name,address=''):
    pattern=(r'private|restric|residen|society|housing|apartment|bungalow|personal|\bflat\b|\bvilla\b|\bchs[l]?\b|\bhsg\b|\bhome\b'
        r'|staff|hostel|quarter|welfare|police|\barmy\b|military|naval|\bnavy\b|defen[cs]e|cantonment|barrack|campus|employee'
        r'|factory|industrial|industries|manufactur|corporat|workplace|institution|college|school|university|institute'
        r'|secretariat|collector|\brbi\b|reserve bank|colony|co.?operat|company|limited|\bltd\b|\bpvt\b|government|govt')
    return bool(re.search(pattern,str(name)+' '+str(address),re.I))


def distance(a,b):
    lat1,lat2=math.radians(a['latitude']),math.radians(b['latitude'])
    h=math.sin((lat2-lat1)/2)**2+math.cos(lat1)*math.cos(lat2)*math.sin(math.radians(b['longitude']-a['longitude'])/2)**2
    return 6371000*2*math.asin(math.sqrt(min(1,h)))


def coordinates(lat,lon):
    if type(lat) not in (int,float) or type(lon) not in (int,float) or not math.isfinite(lat) or not math.isfinite(lon):
        raise ValueError('Invalid directory coordinates')
    if not (15.6 <= lat <= 22.1 and 72.6 <= lon <= 80.95): raise ValueError('Outside service envelope')
    return dict(latitude=float(lat),longitude=float(lon))


def reclaim_record(row, snapshot_date):
    if restricted_access(row.get('access')): raise ValueError('Private/restricted or unrecognised access code excluded')
    if restricted_site(row.get('name'),row.get('address')): raise ValueError('Private/residential venue excluded')
    point=coordinates(row.get('lat'),row.get('lng'))
    name=clean(row.get('name'),255)
    if not name or re.search(r'\b(test|dummy|coming soon)\b',name,re.I): raise ValueError('Test/planned/unnamed record')
    operator=clean(row.get('operator'),128)
    identity=hashlib.sha256(f"{point['latitude']:.7f}|{point['longitude']:.7f}|{normalized(name)}|{normalized(operator)}".encode()).hexdigest()
    access=row.get('access')
    access=clean(access) if isinstance(access,str) else None # Opaque numeric source codes are not decoded as public access.
    connectors=[connector(c.get('type'),c.get('power_kw'),c.get('count')) for c in row.get('connectors') or [] if isinstance(c,dict)]
    return dict(**point,name=name,operator=operator,address=clean(row.get('address'),1000),city=clean(row.get('city'),100),
        external_id='ECI:'+identity,provider='EV_INDIA',connectors=connectors,
        access=access,network=clean(row.get('network')) or None,pricing=clean(row.get('pricing')) or None,
        source_updated_at=clean(row.get('last_updated')) or None,snapshot_date=snapshot_date,
        attribution='EV Charge India dataset — Reclaim Chennai / ev.reclaim.city',
        source_url=ECI_URL,license='ODbL 1.0',license_url=ODBL,
        listed_by=sorted({clean(s) for s in row.get('sources') or [] if clean(s)}))


def ocm_record(row, reference, snapshot_date):
    if row.get('DataProviderID')!=1: raise ValueError('OCM third-party provider licence not selected')
    statuses={s['ID']:s for s in reference['StatusTypes']}
    if statuses.get(row.get('StatusTypeID'),{}).get('IsOperational') is False: raise ValueError('Nonoperational/planned OCM record')
    if row.get('SubmissionStatusTypeID')!=200: raise ValueError('OCM record not published')
    address=row.get('AddressInfo') or {}
    if restricted_site(address.get('Title'),' '.join(str(address.get(k) or '') for k in ('AddressLine1','AddressLine2'))):
        raise ValueError('Private/residential OCM venue excluded')
    point=coordinates(address.get('Latitude'),address.get('Longitude'))
    types={t['ID']:t for t in reference['ConnectionTypes']}
    operators={t['ID']:t for t in reference['Operators']}
    usages={t['ID']:t for t in reference['UsageTypes']}
    usage=usages.get(row.get('UsageTypeID'),{}).get('Title')
    if restricted_access(usage): raise ValueError('Private/restricted OCM usage excluded')
    connectors=[]
    for item in row.get('Connections') or []:
        if statuses.get(item.get('StatusTypeID'),{}).get('IsOperational') is False: continue
        raw=types.get(item.get('ConnectionTypeID'),{}).get('Title','Unknown')
        code='Unknown'
        if 'CCS' in raw and ('Type 2' in raw or 'Type2' in raw): code='CCS2'
        elif 'Type 2' in raw or 'Type2' in raw: code='Type2'
        elif 'CHAdeMO' in raw: code='CHAdeMO'
        elif 'Type 1' in raw: code='Type1'
        elif 'IEC 60309' in raw: code='IEC-60309'
        elif 'BS546' in raw or 'Type D' in raw: code='3-pin/15A'
        connectors.append(connector(code,item.get('PowerKW'),item.get('Quantity')))
    operator=clean(operators.get(row.get('OperatorID'),{}).get('Title'),128)
    if operator in {'(Unknown Operator)','(Business Owner at Location)'}: operator=''
    return dict(**point,name=clean(address.get('Title'),255) or 'EV charging station',operator=operator,
        address=clean(', '.join(v for v in [address.get('AddressLine1'),address.get('AddressLine2')] if isinstance(v,str)),1000),
        city=clean(address.get('Town'),100),external_id='OCM:'+str(int(row['ID'])),provider='OCM',connectors=connectors,
        access=clean(usages.get(row.get('UsageTypeID'),{}).get('Title')) or None,
        network=operator or None,pricing=clean(row.get('UsageCost')) or None,
        source_updated_at=clean(row.get('DateLastVerified')) or None,snapshot_date=snapshot_date,
        attribution='© Open Charge Map contributors',source_url=OCM_URL,
        license='CC BY 4.0',license_url=CCBY,listed_by=['Open Charge Map'])


class Grid:
    def __init__(self): self.cells=defaultdict(list)
    def key(self,p): return math.floor(p['latitude']/.002),math.floor(p['longitude']/.002)
    def add(self,p): self.cells[self.key(p)].append(p)
    def near(self,p):
        x,y=self.key(p)
        return sorted([(distance(p,q),q) for dx in (-1,0,1) for dy in (-1,0,1)
            for q in self.cells[x+dx,y+dy] if distance(p,q)<=100],key=lambda item:item[0])


def strong_match(a,b,meters):
    name=normalized(a['name']); other=normalized(b['name'])
    meaningful=len(name)>=6 and name not in {'charging station','ev charging station','unnamed fuel station openstreetmap'}
    same_name=meaningful and name==other
    same_operator=bool(normalized(a['operator'])) and normalized(a['operator'])==normalized(b['operator'])
    return (same_name and meters<=50) or (same_operator and meters<=12) or (b.get('is_ev') and meters<=5)


def plan_records(records,baseline,boundary,restricted_points=()):
    grid=Grid()
    for row in baseline: grid.add(dict(row,is_baseline=True))
    bindings={}; inserts=[]; review=[]; counts=Counter()
    for record in sorted(records,key=lambda r:(r['provider']!='EV_INDIA',r['external_id'])):
        if any(distance(record,p)<=50 for p in restricted_points):
            counts['restricted_venue_excluded']+=1; continue
        if not boundary.covers(Point(record['longitude'],record['latitude'])):
            counts['outside_boundary']+=1; continue
        near=grid.near(record)
        matches=[row for meters,row in near if strong_match(record,row,meters)]
        if len(matches)==1 and matches[0].get('active',True):
            target=matches[0]
            if target.get('is_baseline') and not target.get('is_ev') and (target.get('source')!='OSM' or target.get('verified')):
                review.append(dict(external_id=record['external_id'],reason='Independent fuel/community station requires review')); continue
            sid=target['id']; counts['matched_existing' if target.get('is_baseline') else 'matched_input']+=1
        elif matches or any(row.get('is_ev') or not row.get('active',True) or row.get('source') not in {'OSM','EV_INDIA','OCM'} or meters<=10 for meters,row in near):
            review.append(dict(external_id=record['external_id'],reason='Ambiguous nearby EV/unknown/inactive site')); continue
        else:
            sid=str(uuid.uuid5(uuid.NAMESPACE_URL,'https://octane.local/ev/'+record['external_id']))
            target=dict(record,id=sid,source=record['provider'],is_ev=True,active=True,is_baseline=False)
            inserts.append(target); grid.add(target); counts['inserted']+=1
        entry=bindings.setdefault(sid,dict(id=sid,name=target['name'],operator=target['operator'],
            address=target.get('address',''),city=target.get('city',record['city']),latitude=target['latitude'],longitude=target['longitude'],
            source=target.get('source',record['provider']),existing=target.get('is_baseline',False),records=[]))
        if record['external_id'] not in {r['external_id'] for r in entry['records']}: entry['records'].append(record)
    return dict(stations=bindings,inserts=inserts,review=review,summary=dict(counts)|dict(review=len(review),bound_stations=len(bindings)))


def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--input',type=Path,required=True);parser.add_argument('--baseline',type=Path,required=True)
    parser.add_argument('--boundary',type=Path,required=True);parser.add_argument('--output',type=Path,required=True)
    args=parser.parse_args(); data=json.loads(args.input.read_text(encoding='utf-8'))
    geo=json.loads(args.boundary.read_text(encoding='utf-8'))
    if geo.get('type')=='FeatureCollection':
        features=[f for f in geo['features'] if f.get('properties',{}).get('ISO3166-2')=='IN-MH'
                  and f.get('properties',{}).get('admin_level')=='4']
        if len(features)!=1: raise ValueError('Expected one Maharashtra state relation')
        geometry=features[0]['geometry']
    else: geometry=geo['geometry'] if geo.get('type')=='Feature' else geo
    boundary=shape(geometry)
    if not boundary.is_valid or not boundary.covers(Point(79.09,21.15)): raise ValueError('Incomplete Maharashtra boundary')
    records=[]; rejected=Counter(); restricted_points=[]
    for raw in data['reclaim']:
        if restricted_access(raw.get('access')) or restricted_site(raw.get('name'),raw.get('address')):
            try: restricted_points.append(coordinates(raw.get('lat'),raw.get('lng')))
            except ValueError: pass
    usages={t['ID']:t for t in data['reference']['UsageTypes']}
    for raw in data['ocm']:
        a=raw.get('AddressInfo') or {}
        if restricted_access(usages.get(raw.get('UsageTypeID'),{}).get('Title')) or restricted_site(a.get('Title'),' '.join(str(a.get(k) or '') for k in ('AddressLine1','AddressLine2'))):
            try: restricted_points.append(coordinates(a.get('Latitude'),a.get('Longitude')))
            except ValueError: pass
    for raw in data['reclaim']:
        try: records.append(reclaim_record(raw,'2026-12-01'))
        except ValueError as error: rejected[str(error)]+=1
    for raw in data['ocm']:
        try: records.append(ocm_record(raw,data['reference'],'2026-04-22'))
        except ValueError as error: rejected[str(error)]+=1
    plan=plan_records(records,json.loads(args.baseline.read_text(encoding='utf-8')),boundary,restricted_points)
    plan.update(source_manifest=data['source_manifest'],rejected=dict(rejected),snapshot_date='2026-12-01')
    args.output.write_text(json.dumps(plan,ensure_ascii=False,indent=2)+'\n',encoding='utf-8')
    print(json.dumps(dict(summary=plan['summary'],rejected=dict(rejected),
        with_connectors=sum(any(r['connectors'] for r in s['records']) for s in plan['stations'].values())),indent=2))


if __name__=='__main__': main()
