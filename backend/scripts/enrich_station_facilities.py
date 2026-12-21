"""Plan a tag-only backfill from a pinned OSM snapshot and a source-row export.

Does not connect to a database. The generated transaction matches exact source
identity, version, timestamp and previous tags, and aborts on any stale row.
"""
import argparse
from datetime import datetime
import hashlib
import json
from pathlib import Path
import re

from app.services.station_facilities import FACILITY_TAG_KEYS, facilities_from_tags

SNAPSHOT_SHA256 = '90daa72630d112e33aa4a24aa79fd5711a5ef1e61d67dcda5fea72b5e30f107f'


def prepare_updates(elements, sources):
    identities = {}
    for element in elements:
        if element.get('type') == 'count':
            continue
        identity = (element['type'], element['id'])
        if identity in identities:
            raise ValueError('Repeated source identity; review the snapshot')
        identities[identity] = element
    updates, skipped = [], []
    for source in sources:
        identity = (source['element_type'], source['element_id'])
        incoming = identities.get(identity)
        if not incoming:
            continue
        additions = {k: v for k, v in incoming['tags'].items() if k in FACILITY_TAG_KEYS}
        if not additions:
            continue
        # These are restored tags from the SAME revision, never a source refresh.
        same_time = (incoming.get('timestamp') is not None and source.get('modified_at') is not None
                     and datetime.fromisoformat(incoming['timestamp'].replace('Z', '+00:00'))
                     == datetime.fromisoformat(source['modified_at'].replace('Z', '+00:00')))
        if source['version'] != incoming.get('version') or not same_time:
            skipped.append(dict(identity=f'{identity[0]}/{identity[1]}', reason='Different/incomplete revision'))
            continue
        if any(k in source['tags'] and source['tags'][k] != value for k, value in additions.items()):
            skipped.append(dict(identity=f'{identity[0]}/{identity[1]}', reason='Existing facility tag differs'))
            continue
        additions = {k: v for k, v in additions.items() if k not in source['tags']}
        if additions:
            updates.append(dict(source, additions=additions))
    return updates, skipped


def transaction(updates, schema):
    if not re.fullmatch(r'[a-z][a-z0-9_]*', schema):
        raise ValueError('Invalid schema')
    payload = json.dumps(updates, ensure_ascii=True)
    delimiter = '$octane_facility_' + hashlib.sha256(payload.encode()).hexdigest()[:20] + '$'
    block = '$octane_block_' + hashlib.sha256(payload.encode()).hexdigest()[:20] + '$'
    assert delimiter not in payload and block not in payload
    return f'''BEGIN;
LOCK TABLE {schema}.osm_station_sources IN SHARE ROW EXCLUSIVE MODE;
DO {block}
DECLARE affected integer;
BEGIN
  UPDATE {schema}.osm_station_sources AS s SET tags = s.tags || p.additions
  FROM jsonb_to_recordset({delimiter}{payload}{delimiter}::jsonb) AS p(
    element_type text, element_id bigint, station_id uuid, version integer,
    modified_at timestamptz, tags jsonb, additions jsonb)
  WHERE s.element_type=p.element_type AND s.element_id=p.element_id
    AND s.station_id=p.station_id AND s.version=p.version
    AND s.modified_at=p.modified_at AND s.tags=p.tags;
  GET DIAGNOSTICS affected = ROW_COUNT;
  IF affected <> {len(updates)} THEN
    RAISE EXCEPTION 'Facility backfill stale: expected {len(updates)} rows, got %; rolled back', affected;
  END IF;
END {block};
COMMIT;
SELECT {len(updates)} AS source_rows_enriched;
'''


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--snapshot', type=Path, required=True)
    parser.add_argument('--sources', type=Path, required=True)
    parser.add_argument('--schema', choices=['public', 'octane'], required=True)
    parser.add_argument('--output', type=Path, required=True)
    args = parser.parse_args()
    raw = args.snapshot.read_bytes()
    if hashlib.sha256(raw).hexdigest() != SNAPSHOT_SHA256:
        parser.error('Snapshot differs from the reviewed Maharashtra source')
    before = json.loads(args.sources.read_text(encoding='utf-8'))
    updates, skipped = prepare_updates(json.loads(raw)['elements'], before['sources'])
    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_text(transaction(updates, args.schema), encoding='utf-8')
    with_facilities = [s for s in updates if facilities_from_tags([s['tags'] | s['additions']])]
    summary = dict(source_sha256=SNAPSHOT_SHA256, source_rows_enriched=len(updates),
                   sources_with_displayed_facilities=len(with_facilities), skipped=skipped,
                   updates=updates)
    args.output.with_suffix('.json').write_text(json.dumps(summary, indent=2)+'\n', encoding='utf-8')
    print(json.dumps({k: v for k, v in summary.items() if k != 'updates'}))


if __name__ == '__main__':
    main()
