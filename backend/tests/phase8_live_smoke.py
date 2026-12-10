"""Read-only local HTTP smoke and database fingerprints; never inserts fixtures.

Run: docker compose exec -T backend python -m tests.phase8_live_smoke
Only prints public counts, checks and table hashes, never profile data or secrets.
"""
import asyncio
import hashlib
import json
from urllib.error import HTTPError
from urllib.request import urlopen
from sqlalchemy import text
from sqlalchemy.ext.asyncio import create_async_engine
from app.core.config import settings


def get(path):
    with urlopen('http://localhost:8000' + path, timeout=15) as response:
        return json.load(response)


async def snapshot():
    engine = create_async_engine(settings.DATABASE_URL)
    data = {}
    async with engine.connect() as db:
        for table in ['users', 'fuel_stations', 'fuel_types', 'station_fuel_types',
                      'availability_reports', 'availability_report_items', 'images']:
            # Identifiers are the fixed allowlist above, never request input.
            values = (await db.execute(text(f'SELECT to_jsonb(t)::text FROM {table} t ORDER BY to_jsonb(t)::text'))).scalars().all()
            data[table] = dict(count=len(values), sha256=hashlib.sha256('\n'.join(values).encode()).hexdigest())
        data['revision'] = await db.scalar(text('SELECT version_num FROM alembic_version'))
    await engine.dispose()
    return data


def main():
    assert get('/health')['status'] == 'healthy'
    catalog = get('/api/v1/fuel-types')
    nearby = get('/api/v1/stations/nearby?latitude=19.033&longitude=73.016')
    assert catalog['fuel_types'] and nearby['stations']
    checked = 2
    for station in nearby['stations']:
        path = '/api/v1/stations/' + station['id']
        details = get(path)
        assert details['fuel_types'] == station['fuel_types']
        assert details['freshness_policy'] == nearby['freshness_policy']
        assert 'created_by' not in details
        for suffix in ['/reports?limit=1', '/evidence?limit=1']:
            page = get(path + suffix)
            assert len(page['items']) <= 1 and isinstance(page['has_more'], bool)
        assert isinstance(get(path + '/images?limit=1'), list)
        checked += 4
    for suffix in ['stats', 'reports', 'stations', 'evidence']:
        try:
            get('/api/v1/users/me/' + suffix)
        except HTTPError as error:
            assert error.code == 401
        else:
            raise AssertionError('Private endpoint allowed anonymous access')
        checked += 1
    print(json.dumps(dict(public_and_auth_checks=checked,
        discovered_stations=len(nearby['stations']), active_fuels=len(catalog['fuel_types']),
        development_snapshot=asyncio.run(snapshot())), sort_keys=True))


if __name__ == '__main__':
    main()
