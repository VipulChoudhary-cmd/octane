"""Read-only row preservation audit for migration/import; outputs hashes, not profiles."""
import argparse
import asyncio
import hashlib
import json
from pathlib import Path

from sqlalchemy import text
from sqlalchemy.ext.asyncio import create_async_engine
from app.core.config import settings

TABLES = ["users", "fuel_stations", "fuel_types", "station_fuel_types", "availability_reports", "availability_report_items", "images"]


async def snapshot():
    engine = create_async_engine(settings.DATABASE_URL, echo=False)
    data = {}
    async with engine.connect() as db:
        tables = TABLES + (["osm_station_sources"] if await db.scalar(text("SELECT to_regclass('osm_station_sources')")) else [])
        for table in tables:
            rows = (await db.execute(text(f"SELECT to_jsonb(t)::text FROM {table} t"))).scalars().all()
            # Hash complete rows. Multiset permits new stations/offerings while
            # proving every existing row remains byte-for-byte represented.
            data[table] = sorted(hashlib.sha256(row.encode()).hexdigest() for row in rows)
        data["revision"] = await db.scalar(text("SELECT version_num FROM alembic_version"))
        data["view_hash"] = hashlib.sha256((await db.scalar(text("SELECT pg_get_viewdef('station_current_availability'::regclass)"))).encode()).hexdigest()
    await engine.dispose()
    return data


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("--save", type=Path)
    p.add_argument("--compare", type=Path)
    args = p.parse_args()
    current = asyncio.run(snapshot())
    if args.compare:
        before = json.loads(args.compare.read_text())
        for table in TABLES:
            assert set(before[table]) <= set(current[table]), f"Existing row changed/missing in {table}"
            if table not in {"fuel_stations", "station_fuel_types"}:
                assert before[table] == current[table], f"Unexpected mutation in {table}"
        if "osm_station_sources" in before:
            assert set(before["osm_station_sources"]) <= set(current["osm_station_sources"]), "Source rows changed"
        assert before["view_hash"] == current["view_hash"], "Availability view changed"
        print("Every pre-existing row and current availability view preserved.")
    if args.save:
        args.save.parent.mkdir(parents=True, exist_ok=True)
        args.save.write_text(json.dumps(current, indent=2) + "\n")
    print(json.dumps({table: len(current[table]) for table in tables_in(current)} | {"revision": current["revision"]}))


def tables_in(data):
    return [*TABLES, *(["osm_station_sources"] if "osm_station_sources" in data else [])]


if __name__ == "__main__":
    main()
