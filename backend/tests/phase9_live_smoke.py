"""Read-only live HTTP and SQL checks for the actual local imported dataset."""
import asyncio
import json
from urllib.parse import urlencode

from sqlalchemy import text
from sqlalchemy.ext.asyncio import create_async_engine

from app.core.config import settings
from tests.phase8_live_smoke import get


async def imported():
    engine = create_async_engine(settings.DATABASE_URL, echo=False)
    async with engine.connect() as db:
        rows = (await db.execute(text("""SELECT s.id::text, s.name, s.created_by, s.source,
            s.is_verified, s.verification_status, ST_Y(s.location::geometry) lat,
            ST_X(s.location::geometry) lon, count(f.station_id) offerings
            FROM fuel_stations s JOIN osm_station_sources o ON o.station_id=s.id
            LEFT JOIN station_fuel_types f ON f.station_id=s.id AND f.is_available_product
            GROUP BY s.id ORDER BY s.id"""))).mappings().all()
        metrics = (await db.execute(text("""SELECT
            (SELECT count(*) FROM fuel_stations) stations,
            (SELECT count(*) FROM osm_station_sources) osm_sources,
            (SELECT count(*) FROM users) users,
            (SELECT count(*) FROM availability_reports) reports,
            (SELECT count(*) FROM availability_report_items) items,
            (SELECT count(*) FROM images) evidence"""))).mappings().one()
    await engine.dispose()
    return rows, dict(metrics)


def main():
    rows, metrics = asyncio.run(imported())
    assert rows, "No actual OSM-linked stations to check"
    checks = 0
    ids = {row["id"] for row in rows}
    base = "/api/v1/stations/nearby?latitude=19.033&longitude=73.016"
    unverified = get(base + "&verification=UNVERIFIED")["stations"]
    assert ids <= {s["id"] for s in unverified}
    verified = get(base + "&verification=VERIFIED")["stations"]
    assert not ids.intersection(s["id"] for s in verified)
    checks += 2
    catalog = {f["name"]: f["id"] for f in get('/api/v1/fuel-types')["fuel_types"]}
    checks += 1
    expected_by_fuel = {fuel_id: set() for fuel_id in catalog.values()}
    for row in rows:
        assert row["source"] == "OSM" and row["created_by"] is None and not row["is_verified"]
        assert row["verification_status"] == "COMMUNITY_ADDED"
        assert settings.STATION_SCOPE_SOUTH <= row["lat"] <= settings.STATION_SCOPE_NORTH
        assert settings.STATION_SCOPE_WEST <= row["lon"] <= settings.STATION_SCOPE_EAST
        detail = get('/api/v1/stations/' + row["id"])
        assert len(detail["fuel_types"]) == row["offerings"]
        assert detail["report_count"] == detail["evidence_count"] == 0
        assert "element_id" not in detail and "created_by" not in detail
        for fuel in detail["fuel_types"]:
            assert fuel["availability_status"] == "UNKNOWN" and fuel["reported_at"] is None and fuel["freshness"] is None
            expected_by_fuel[fuel["id"]].add(row["id"])
        search = get(base + '&' + urlencode(dict(q=row["name"])))
        assert row["id"] in {s["id"] for s in search["stations"]}
        for suffix in ["reports", "evidence"]:
            assert get('/api/v1/stations/' + row["id"] + '/' + suffix)["items"] == []
        checks += 4
    for fuel_id, expected in expected_by_fuel.items():
        result = get(base + '&' + urlencode(dict(fuel_type_id=fuel_id)))
        assert ids.intersection(s["id"] for s in result["stations"]) == expected
        checks += 1
    print(json.dumps(dict(phase9_read_only_http_checks=checks, imported=len(rows),
        without_known_offerings=sum(row["offerings"] == 0 for row in rows), database=metrics), sort_keys=True))


if __name__ == "__main__":
    main()
