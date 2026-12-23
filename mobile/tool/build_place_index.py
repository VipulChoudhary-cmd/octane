"""Build an offline Maharashtra subset from the licensed GeoNames export.

Download IN.zip, admin1CodesASCII.txt and admin2Codes.txt from
https://download.geonames.org/export/dump/ then pass --input-dir.
No account, secret, API or database writes are involved.
"""
import argparse
from datetime import datetime, timezone
import gzip
import hashlib
import json
from pathlib import Path
import zipfile

root = Path(__file__).resolve().parents[2]
parser = argparse.ArgumentParser()
parser.add_argument('--input-dir', type=Path, required=True)
args = parser.parse_args()
folder = args.input_dir
admin1 = [line.split('\t') for line in (folder/'admin1CodesASCII.txt').read_text(encoding='utf-8').splitlines()]
state = next(r[0] for r in admin1 if len(r)>1 and r[0].startswith('IN.') and r[1]=='Maharashtra')
admin2 = {r[0]: r[2] or r[1] for line in (folder/'admin2Codes.txt').read_text(encoding='utf-8').splitlines()
          if len(r:=line.split('\t'))>=3}
landmarks = {'RSTN':'Railway station','RSTP':'Railway station','AIRP':'Airport',
             'UNIV':'University','HSP':'Hospital','MKT':'Market','MALL':'Shopping centre',
             'MNMT':'Monument','MUS':'Museum','TMPL':'Temple'}
items = []
with zipfile.ZipFile(folder/'IN.zip') as archive:
    for line in archive.read('IN.txt').decode('utf-8').splitlines():
        r = line.split('\t')
        if len(r)!=19 or r[8]!='IN' or 'IN.'+r[10]!=state:
            continue
        if r[6]=='P' and r[7] not in {'PPLQ','PPLH','PPLW'}:
            kind = 'Locality' if r[7]=='PPLX' else 'Place'
        elif r[6]=='S' and r[7] in landmarks:
            kind = landmarks[r[7]]
        elif r[7] in {'ADM1','ADM2'}:
            kind = 'State' if r[7]=='ADM1' else 'District'
        else:
            continue
        lat,lon=float(r[4]),float(r[5])
        if not (15.60<=lat<=22.10 and 72.60<=lon<=80.95):
            continue
        name=r[2] or r[1]
        aliases=list(dict.fromkeys([r[1],*r[3].split(',')]))
        aliases=[s for s in aliases if s and s!=name and len(s)<=100][:20]
        district=admin2.get(state+'.'+r[11],'')
        items.append([r[0],name,aliases,district,lat,lon,kind,int(r[14] or 0)])
items.sort(key=lambda r:(-r[7],r[1],r[0]))
payload=dict(version=1,snapshot_date=datetime.now(timezone.utc).date().isoformat(),
    attribution='GeoNames.org',license='CC BY 4.0',license_url='https://creativecommons.org/licenses/by/4.0/',
    source_url='https://download.geonames.org/export/dump/',changes='Maharashtra places, districts and selected landmarks; filtered, shortened aliases and compact columns.',
    source_sha256={n:hashlib.sha256((folder/n).read_bytes()).hexdigest() for n in ['IN.zip','admin1CodesASCII.txt','admin2Codes.txt']},
    columns=['id','name','aliases','district','latitude','longitude','kind','population'],items=items)
raw=(json.dumps(payload,ensure_ascii=False,separators=(',',':'))+'\n').encode('utf-8')
target=root/'mobile/assets/places/maharashtra.json'
target.parent.mkdir(parents=True,exist_ok=True)
target.write_bytes(raw)
(root/'backend/app/reference_data/maharashtra_places.json.gz').write_bytes(gzip.compress(raw,mtime=0))
print(json.dumps(dict(places=len(items),json_bytes=len(raw),sha256=hashlib.sha256(raw).hexdigest(),
    known=[r[1] for r in items if r[1].lower() in {'kharghar','pune','mumbai','nagpur'}]),indent=2))
