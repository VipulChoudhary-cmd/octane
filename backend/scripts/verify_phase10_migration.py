"""Read-only preservation audit, excluding only the four additive moderation columns."""
import argparse
import asyncio
import hashlib
import json
from pathlib import Path
from sqlalchemy import text
from sqlalchemy.ext.asyncio import create_async_engine
from app.core.config import settings
from scripts.verify_osm_import import TABLES


async def snapshot():
    engine = create_async_engine(settings.DATABASE_URL, echo=False)
    data = {}
    async with engine.connect() as db:
        for table in [*TABLES, 'osm_station_sources']:
            exclusion = " - ARRAY['moderation_state','moderation_reason','moderated_by','moderated_at']" if table in ('availability_reports', 'images') else ''
            rows = (await db.execute(text(f'SELECT (to_jsonb(t){exclusion})::text FROM {table} t'))).scalars().all()
            data[table] = sorted(hashlib.sha256(row.encode()).hexdigest() for row in rows)
        data['revision'] = await db.scalar(text('SELECT version_num FROM alembic_version'))
        data['view_hash'] = hashlib.sha256((await db.scalar(text("SELECT pg_get_viewdef('station_current_availability'::regclass)"))).encode()).hexdigest()
        if data['revision'] in ('20261210_04','20261212_05'):
            for table in ('availability_reports', 'images'):
                # Migration defaults do not hide or claim to have reviewed old content.
                data[table + '_visible'] = await db.scalar(text(f"SELECT count(*) FROM {table} WHERE moderation_state='VISIBLE' AND moderated_at IS NULL AND moderated_by IS NULL AND moderation_reason IS NULL"))
            data['phase10_counts'] = {table: await db.scalar(text(f'SELECT count(*) FROM {table}')) for table in
                ('contribution_receipts', 'fuel_suggestions', 'moderation_audit')}
    await engine.dispose()
    return data


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--save', type=Path)
    parser.add_argument('--compare', type=Path)
    args = parser.parse_args()
    current = asyncio.run(snapshot())
    if args.compare:
        before = json.loads(args.compare.read_text(encoding='utf-8-sig'))
        for table in [*TABLES, 'osm_station_sources']:
            assert before[table] == current[table], f'Existing records changed in {table}'
        assert current['revision'] == '20261210_04'
        for table in ('availability_reports', 'images'):
            assert current[table + '_visible'] == len(current[table]), 'Unexpected moderation of historical content'
        assert all(count == 0 for count in current['phase10_counts'].values()), 'Unexpected administrative/contribution records'
        print('All original columns/rows, ownership and OSM identities preserved; additive moderation defaults are neutral. View change is intentional and tested separately.')
    if args.save:
        args.save.parent.mkdir(parents=True, exist_ok=True)
        args.save.write_text(json.dumps(current, indent=2) + '\n', encoding='utf-8')
    print(json.dumps({table: len(current[table]) for table in [*TABLES, 'osm_station_sources']} |
                     {'revision': current['revision'], 'phase10_counts': current.get('phase10_counts', {})}))


if __name__ == '__main__':
    main()
