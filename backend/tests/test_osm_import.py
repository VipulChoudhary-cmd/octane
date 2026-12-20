"""Offline OSM fixtures plus real isolated PostgreSQL/PostGIS persistence/spatial tests."""
from datetime import datetime, timezone
import json
from pathlib import Path
import uuid

import httpx
import pytest
from sqlalchemy import event, select, text
from sqlalchemy.exc import IntegrityError
from sqlalchemy.orm import Session

from app.core.config import settings
from app.models import FuelStation, OsmStationSource, StationFuelType
from app.services import osm_import as osm
from scripts.import_osm_stations import execute_import, parser, run, target_database
from .test_station_contributions import station_api, payload, LAT, LON, PETROL, DIESEL
from .test_history import history

CATALOG = {"DIESEL": uuid.uuid4(), "PETROL": uuid.uuid4(), "CNG": uuid.uuid4()}
FIXTURE = Path(__file__).parent / "fixtures/osm/synthetic_nerul.json"


def fixture():
    return json.loads(FIXTURE.read_text())


def node(**changes):
    return fixture()["elements"][0] | changes


def dataset(*elements):
    return dict(elements=list(elements))


async def test_retrieval_query_headers_metadata_and_completion(monkeypatch):
    monkeypatch.setattr(settings, "STATION_SCOPE_SOUTH", 19.016)
    seen = []
    def handler(request):
        seen.append(request)
        assert request.headers["user-agent"].startswith("Octane-")
        assert request.method == "POST" and b"out+meta+center" in request.content
        expected = ",".join(map(str, osm.bounds())).replace(",", "%2C").encode()
        assert expected in request.content
        return httpx.Response(200, json=fixture())
    async with httpx.AsyncClient(transport=httpx.MockTransport(handler)) as client:
        data = await osm.fetch_overpass(client=client)
    assert len(seen) == 1 and len(osm.validate_response(data)) == 3
    assert data["octane_retrieval"]["retrieved_at"] and data["octane_retrieval"]["bbox"][0] == 19.016
    for kind in ["node", "way", "relation"]:
        assert f'{kind}["amenity"="fuel"]' in osm.overpass_query()


@pytest.mark.parametrize("mode,expected", [("429", "rate limited"), ("500", "HTTP 500"), ("504", "HTTP 504"),
    ("redirect", "HTTP 302"), ("timeout", "timed out"), ("network", "network"),
    ("json", "invalid JSON"), ("malformed", "elements array"), ("remark", "incomplete"), ("no_count", "completion count")])
async def test_retrieval_failures_make_one_request(mode, expected):
    calls = []
    def handler(request):
        calls.append(request)
        if mode == "timeout":
            raise httpx.ReadTimeout("private diagnostic")
        if mode == "network":
            raise httpx.ConnectError("private diagnostic")
        if mode.isdigit():
            return httpx.Response(int(mode))
        if mode == "redirect":
            return httpx.Response(302, headers={"location": "https://example.invalid"})
        if mode == "json":
            return httpx.Response(200, content=b"not JSON")
        value = {"malformed": {}, "remark": dict(elements=[], remark="timeout"), "no_count": dataset()}[mode]
        return httpx.Response(200, json=value)
    async with httpx.AsyncClient(transport=httpx.MockTransport(handler)) as client:
        with pytest.raises(osm.OsmImportError, match=expected):
            await osm.fetch_overpass(client=client)
    assert len(calls) == 1


@pytest.mark.parametrize("value", [None, [], {}, dict(elements={}), dict(elements=[], remark="runtime error"),
    dict(elements=[dict(type="count", tags={"total": "1"})]),
    dict(elements=[dict(type="count", tags={})])])
def test_malformed_or_incomplete_response_rejected(value):
    with pytest.raises(osm.OsmImportError):
        osm.validate_response(value)


def test_empty_response_is_valid_and_not_a_deletion_instruction():
    assert osm.validate_response(dict(elements=[])) == []
    assert osm.validate_response(dict(elements=[dict(type="count", tags={"total": "0"})]), require_count=True) == []


@pytest.mark.parametrize("index", [0, 1, 2])
def test_nodes_ways_relations_and_stable_namespaces(index):
    candidate = osm.normalize_element(fixture()["elements"][index], CATALOG)
    assert candidate.identity.startswith(["node/", "way/", "relation/"][index])
    assert 19.015 <= candidate.latitude <= 19.055
    if index == 2:
        assert candidate.name == "Unnamed fuel station (OpenStreetMap)" and not candidate.fuel_codes


@pytest.mark.parametrize("changes", [dict(lat=None), dict(lat=True), dict(lat="19.03"), dict(lat=float("nan")),
    dict(lon=float("inf")), dict(lat=91), dict(lon=-181), dict(lat=24.3), dict(lon=72.0),
    dict(type="way"), dict(type="relation", center={}), dict(type="area"), dict(id=True), dict(id=0),
    dict(tags=None), dict(tags={"amenity": "cafe"}), dict(version=0), dict(timestamp="bad"),
    dict(timestamp="2026-12-01T00:00:00")])
def test_incomplete_invalid_and_outside_elements(changes):
    with pytest.raises(osm.OsmImportError):
        osm.normalize_element(node(**changes), CATALOG)


def test_optional_fields_whitespace_address_fallback_and_provenance():
    tags = {"amenity": "fuel", "brand": "  Mixed  Brand ", "operator": " Actual  Operator ",
        "addr:street": "Partial Road", "addr:suburb": "Nerul", "opening_hours": "24/7", "unrelated": "drop"}
    c = osm.normalize_element(node(tags=tags), CATALOG)
    assert c.name == c.brand == "Mixed Brand" and c.operator == "Actual Operator"
    assert c.address == "Partial Road, Nerul" and "unrelated" not in c.tags
    assert c.tags["opening_hours"] == "24/7" and not c.fuel_codes
    del tags["brand"]
    assert osm.normalize_element(node(tags=tags), CATALOG).name == "Actual Operator"
    tags["name"] = " Official  OSM Name "
    assert osm.normalize_element(node(tags=tags), CATALOG).name == "Official OSM Name"


def test_fuel_mapping_is_explicit_conservative_and_catalog_driven():
    codes, issues = osm.fuel_mapping({"fuel:diesel": "yes", "fuel:cng": "1", "fuel:octane_91": "true",
        "fuel:octane_95": "yes", "fuel:octane_100": "yes", "fuel:octane_92": "yes",
        "fuel:octane_98": "yes", "fuel:lpg": "yes", "fuel:petrol": "yes", "fuel:diesel:class2": "yes"}, CATALOG)
    assert codes == ["CNG", "DIESEL", "PETROL"]
    assert set(issues) == {"fuel:octane_95", "fuel:octane_100", "fuel:octane_92", "fuel:octane_98", "fuel:lpg", "fuel:petrol", "fuel:diesel:class2"}
    assert osm.fuel_mapping({"fuel:diesel": "no", "fuel:cng": "false", "fuel:octane_91": "0"}, CATALOG) == ([], {})
    assert osm.fuel_mapping({}, CATALOG) == ([], {})
    assert osm.fuel_mapping({"fuel:diesel": "yes"}, {})[0] == []
    assert osm.fuel_mapping({"fuel:diesel": "sometimes"}, CATALOG)[1]


def test_cli_defaults_and_target_guard_do_not_reveal_credentials(monkeypatch):
    assert not parser().parse_args([]).apply
    with pytest.raises(SystemExit):
        parser().parse_args(["--apply", "--dry-run"])
    monkeypatch.setattr(settings, "ENVIRONMENT", "development")
    url = "postgresql+asyncpg://private:secret@localhost:5432/octane"
    assert target_database(url, apply=True, expected="octane") == "localhost:5432/octane"
    for value, expected in [(url, None), (url, "other"), (url.replace("localhost", "remote.example"), "octane")]:
        with pytest.raises(osm.OsmImportError):
            target_database(value, apply=True, expected=expected)
    monkeypatch.setattr(settings, "ENVIRONMENT", "production")
    with pytest.raises(osm.OsmImportError):
        target_database(url, apply=True, expected="octane")


async def test_cli_failed_input_writes_clear_failure_report(tmp_path):
    input_file = tmp_path / "bad.json"
    input_file.write_text('{"elements": [], "remark": "timeout"}')
    prefix = tmp_path / "result"
    result = await run(parser().parse_args(["--input", str(input_file), "--report-prefix", str(prefix)]))
    assert result == 1
    assert json.loads(prefix.with_suffix(".failure.json").read_text())["status"] == "failed"


@pytest.fixture
async def osm_db(station_api):
    client, headers, engine, sessions, *_ = station_api
    async with sessions() as db:
        before = set((await db.scalars(select(FuelStation.id))).all())
    try:
        yield client, headers, engine, sessions
    finally:
        async with sessions() as db:
            new_ids = set((await db.scalars(select(FuelStation.id))).all()) - before
            if new_ids:
                await db.execute(text("DELETE FROM osm_station_sources WHERE station_id = ANY(:ids)"), {"ids": list(new_ids)})
                await db.execute(text("DELETE FROM fuel_stations WHERE id = ANY(:ids)"), {"ids": list(new_ids)})
                await db.commit()


async def counts(sessions):
    async with sessions() as db:
        return {name: await db.scalar(text(f"SELECT count(*) FROM {name}")) for name in
            ["fuel_stations", "osm_station_sources", "station_fuel_types", "availability_reports", "availability_report_items", "images"]}


async def test_real_dry_run_has_no_writes_and_reports_incomplete_fuels(osm_db):
    _, _, _, sessions = osm_db
    before = await counts(sessions)
    report = await execute_import(sessions, fixture())
    assert report["summary"]["inserts"] == 3 and report["summary"]["new_fuel_associations"] == 3
    assert report["summary"]["without_known_fuels"] == 1
    assert report["candidates"][0]["fuel_issues"]["fuel:octane_95"]
    assert report["executed"]["inserted"] == 0 and not report["applied"]
    assert before == await counts(sessions)
    assert len(report["seed_review"]) == 4
    assert "Unknown offerings" in osm.markdown_report(report)


async def test_real_repeated_identity_in_one_input_requires_review(osm_db):
    _, _, _, sessions = osm_db
    before = await counts(sessions)
    report = await execute_import(sessions, dataset(node(), node(tags={"amenity": "fuel", "name": "Conflicting second version"})), apply=True)
    assert report["summary"]["unresolved_conflicts"] == 2 and report["executed"]["inserted"] == 0
    assert await counts(sessions) == before


async def test_real_cli_partial_review_exit_and_geographic_rejections(osm_db, monkeypatch, tmp_path):
    _, _, engine, sessions = osm_db
    monkeypatch.setattr(settings, "DATABASE_URL", engine.url.render_as_string(hide_password=False))
    monkeypatch.setattr(settings, "ENVIRONMENT", "development")
    input_file = tmp_path / "review.json"
    input_file.write_text(json.dumps(dataset(node(lat=24.3), node(lat=None), node(), node())), encoding="utf-8")
    before = await counts(sessions)
    prefix = tmp_path / "review"
    status = await run(parser().parse_args(["--input", str(input_file), "--apply", "--expect-database", engine.url.database,
        "--report-prefix", str(prefix)]))
    assert status == 2
    report = json.loads(prefix.with_suffix(".json").read_text())
    assert report["summary"]["out_of_scope"] == report["summary"]["malformed_or_invalid"] == 1
    assert report["summary"]["unresolved_conflicts"] == 2 and not report["executed"]["inserted"]
    assert await counts(sessions) == before


async def test_real_apply_idempotency_no_synthetic_reports_and_no_deletion(osm_db):
    _, _, _, sessions = osm_db
    before = await counts(sessions)
    applied = await execute_import(sessions, fixture(), apply=True)
    assert applied["executed"]["inserted"] == 3
    after = await counts(sessions)
    for table in ["availability_reports", "availability_report_items", "images"]:
        assert after[table] == before[table]
    repeat = await execute_import(sessions, fixture(), apply=True)
    assert repeat["summary"]["unchanged"] == 3 and repeat["executed"]["inserted"] == repeat["executed"]["updated"] == 0
    assert [e["station_id"] for e in applied["candidates"]] == [e["station_id"] for e in repeat["candidates"]]
    assert await counts(sessions) == after
    empty = await execute_import(sessions, dataset(), apply=True)
    assert not empty["candidates"] and await counts(sessions) == after


@pytest.mark.parametrize("kind", ["node", "way", "relation"])
async def test_real_identity_namespaces_are_independent(osm_db, kind):
    _, _, _, sessions = osm_db
    e = node(type=kind, center=dict(lat=19.02, lon=73.0))
    result = await execute_import(sessions, dataset(e), apply=True)
    assert result["summary"]["inserts"] == 1
    other = node(type="relation" if kind != "relation" else "node", lat=19.02, lon=73.03, center=dict(lat=19.02, lon=73.03))
    second = await execute_import(sessions, dataset(other), apply=True)
    assert second["summary"]["inserts"] == 1 and second["summary"]["already_imported"] == 0


@pytest.mark.parametrize("same_name", [True, False])
async def test_real_node_way_overlap_group_is_skipped_without_merging(osm_db, same_name):
    _, _, _, sessions = osm_db
    a = node()
    b = node(type="way", id=a["id"] + 1, center=dict(lat=a["lat"], lon=a["lon"] + .0002),
        tags=a["tags"] if same_name else {"amenity": "fuel", "name": "Distinct station", "brand": "Other"})
    first = await execute_import(sessions, dataset(a, b), apply=True)
    reverse = await execute_import(sessions, dataset(b, a))
    assert first["summary"]["unresolved_conflicts"] == 2 and first["summary"]["inserts"] == 0
    assert first["summary"] == reverse["summary"]
    assert len(first["candidates"][0]["input_overlaps"]) == 1


async def test_real_seed_conflict_is_reported_without_touching_historical_flags(osm_db):
    _, _, _, sessions = osm_db
    async with sessions() as db:
        before = await db.scalar(text("SELECT to_jsonb(t)::text FROM fuel_stations t WHERE id='10000000-0000-0000-0000-000000000001'"))
    report = await execute_import(sessions, dataset(node(lat=19.03305, lon=73.01625,
        tags={"amenity": "fuel", "name": "Indian Oil Auto Care Centre", "operator": "Indian Oil"})), apply=True)
    assert report["summary"]["unresolved_conflicts"] == 1
    assert report["candidates"][0]["nearby"][0]["proposed_association"]
    async with sessions() as db:
        assert await db.scalar(text("SELECT to_jsonb(t)::text FROM fuel_stations t WHERE id='10000000-0000-0000-0000-000000000001'")) == before


@pytest.mark.parametrize("distance,conflict", [(29, True), (99, True), (101, False)])
async def test_real_postgis_matching_distance_bands(osm_db, distance, conflict):
    _, _, _, sessions = osm_db
    await execute_import(sessions, dataset(node()), apply=True)
    async with sessions() as db:
        lat, lon = (await db.execute(text("SELECT ST_Y(p::geometry),ST_X(p::geometry) FROM (SELECT ST_Project(ST_SetSRID(ST_MakePoint(73.03,19.05),4326)::geography, CAST(:d AS double precision), CAST(3.14 AS double precision)) p) x"), dict(d=distance))).one()
    report = await execute_import(sessions, dataset(node(id=node()["id"] + 1, lat=lat, lon=lon,
        tags={"amenity": "fuel", "name": "Different physical candidate", "operator": "Different"})))
    assert bool(report["summary"]["unresolved_conflicts"]) == conflict


async def test_real_source_updates_are_additive_and_station_fields_protected(osm_db):
    _, _, _, sessions = osm_db
    first = await execute_import(sessions, dataset(node()), apply=True)
    station_id = uuid.UUID(first["candidates"][0]["station_id"])
    async with sessions() as db:
        before = await db.scalar(text("SELECT to_jsonb(t)::text FROM fuel_stations t WHERE id=:id"), dict(id=station_id))
    updated = node(version=2, timestamp="2026-12-02T10:00:00Z", lat=19.0502,
        tags={"amenity": "fuel", "name": "Changed source name", "fuel:cng": "yes", "fuel:diesel": "no"})
    report = await execute_import(sessions, dataset(updated), apply=True)
    assert report["summary"]["updates"] == 1 and report["summary"]["new_fuel_associations"] == 1
    async with sessions() as db:
        assert await db.scalar(text("SELECT to_jsonb(t)::text FROM fuel_stations t WHERE id=:id"), dict(id=station_id)) == before
        assert len((await db.scalars(select(StationFuelType).where(StationFuelType.station_id == station_id))).all()) == 3
    assert (await execute_import(sessions, dataset(node()), apply=True))["summary"]["unchanged"] == 1
    assert (await execute_import(sessions, dataset(updated), apply=True))["summary"]["unchanged"] == 1


async def test_real_verification_and_inactive_associations_are_preserved(osm_db):
    _, _, _, sessions = osm_db
    first = await execute_import(sessions, dataset(node()), apply=True)
    station_id = first["candidates"][0]["station_id"]
    async with sessions() as db:
        await db.execute(text("UPDATE fuel_stations SET is_verified=true,verification_status='VERIFIED' WHERE id=:id"), dict(id=station_id))
        await db.execute(text("UPDATE station_fuel_types SET is_available_product=false WHERE station_id=:id"), dict(id=station_id))
        await db.commit()
    report = await execute_import(sessions, dataset(node(version=2, tags={"amenity": "fuel", "fuel:cng": "yes"})), apply=True)
    assert report["candidates"][0]["is_verified"] is True and not report["candidates"][0]["new_fuel_codes"]
    async with sessions() as db:
        assert await db.scalar(text("SELECT count(*) FROM station_fuel_types WHERE station_id=:id AND is_available_product"), dict(id=station_id)) == 0


async def test_real_constraint_failure_rolls_back_entire_batch(osm_db):
    _, _, _, sessions = osm_db
    before = await counts(sessions)
    # Fail the provenance INSERT after station flush, using a real DB FK error.
    def break_fk(session, flush_context, instances):
        for source in session.new:
            if isinstance(source, OsmStationSource):
                source.station_id = uuid.uuid4()
    event.listen(Session, "before_flush", break_fk)
    try:
        with pytest.raises(IntegrityError):
            await execute_import(sessions, fixture(), apply=True)
    finally:
        event.remove(Session, "before_flush", break_fk)
    assert before == await counts(sessions)


async def test_real_unique_external_identity_constraint(osm_db):
    _, _, _, sessions = osm_db
    first = await execute_import(sessions, dataset(node()), apply=True)
    async with sessions() as db:
        db.add(OsmStationSource(element_type="node", element_id=node()["id"],
            station_id=uuid.UUID(first["candidates"][0]["station_id"]), imported_at=datetime.now(timezone.utc), tags={}))
        with pytest.raises(IntegrityError):
            await db.commit()
        await db.rollback()


async def test_real_community_owner_report_evidence_and_stats_preserved(osm_db, history):
    client, headers, _, sessions = osm_db
    before = (await client.get('/api/v1/users/me/stats', headers=headers)).json()
    original = (await client.get(f"/api/v1/stations/{history['station']}")).json()
    # Imported exact-source metadata must not overwrite a community station either.
    async with sessions() as db:
        db.add(OsmStationSource(element_type="node", element_id=node()["id"],
            station_id=uuid.UUID(history["station"]), imported_at=datetime.now(timezone.utc), tags={}))
        await db.commit()
    await execute_import(sessions, fixture(), apply=True)
    assert (await client.get('/api/v1/users/me/stats', headers=headers)).json() == before
    assert (await client.get(f"/api/v1/stations/{history['station']}")).json() == original
    assert (await client.get(f"/api/v1/stations/{history['station']}/reports")).json()["items"]
    assert (await client.get(f"/api/v1/stations/{history['station']}/evidence")).json()["items"]


async def test_real_imported_discovery_search_details_filters_history_and_unknown(osm_db):
    client, headers, _, sessions = osm_db
    before_stats = (await client.get('/api/v1/users/me/stats', headers=headers)).json()
    report = await execute_import(sessions, fixture(), apply=True)
    for e in report["candidates"]:
        station_id = e["station_id"]
        detail = (await client.get(f'/api/v1/stations/{station_id}')).json()
        assert detail["source"] == "OSM" and not detail["is_verified"]
        assert "osm_station_sources" not in str(detail) and "element_id" not in str(detail)
        assert all(f["availability_status"] == "UNKNOWN" and f["reported_at"] is None for f in detail["fuel_types"])
        query = dict(latitude=e["latitude"], longitude=e["longitude"], q=e["name"], verification="UNVERIFIED")
        found = (await client.get('/api/v1/stations/nearby', params=query)).json()["stations"]
        assert station_id in {s["id"] for s in found}
        assert not (await client.get('/api/v1/stations/nearby', params=query | dict(verification="VERIFIED"))).json()["stations"]
        petrol = (await client.get('/api/v1/stations/nearby', params=query | dict(fuel_type_id=PETROL))).json()["stations"]
        assert (station_id in {s["id"] for s in petrol}) == ("PETROL" in e["fuel_codes"])
        for suffix in ["reports", "evidence"]:
            assert (await client.get(f'/api/v1/stations/{station_id}/{suffix}')).json()["items"] == []
        if not e["fuel_codes"]:
            invalid = await client.post('/api/v1/reports/availability', headers=headers, json=dict(station_id=station_id,
                fuel_type_id=PETROL, availability_status="AVAILABLE", latitude=e["latitude"], longitude=e["longitude"], gps_accuracy_meters=5))
            assert invalid.status_code == 422
    assert (await client.get('/api/v1/users/me/stats', headers=headers)).json() == before_stats


def test_charger_requires_explicit_socket():
    catalog = {"EV_FAST_DC": 1, "EV_SLOW_AC": 2}
    tags = {"amenity": "charging_station", "name:en": "Test charger"}
    charger = osm.normalize_element(node(tags=tags), catalog)
    assert charger.name == "Test charger" and not charger.fuel_codes
    tags.update({"socket:type2_combo": "2", "socket:type2": "no"})
    assert osm.normalize_element(node(tags=tags), catalog).fuel_codes == ["EV_FAST_DC"]
    for kind in osm.ELEMENT_TYPES:
        assert f'{kind}["amenity"="charging_station"]' in osm.overpass_query(["sanpada"])


@pytest.mark.parametrize("locality,lat,lon", [
    ("airoli", 19.1586, 72.9994), ("ghansoli", 19.123, 73.00),
    ("vashi", 19.077, 72.998), ("belapur", 19.018, 73.04),
    ("kharghar", 19.045, 73.07), ("kamothe", 19.018, 73.095),
    ("kalamboli", 19.033, 73.105), ("taloja", 19.08, 73.10),
    ("ulwe", 18.975, 73.025), ("panvel", 18.9944, 73.1139),
])
def test_regional_scope_accepts_expanded_localities(locality, lat, lon):
    from app.services.station_contributions import check_scope
    check_scope(lat, lon)
    candidate = osm.normalize_element(node(lat=lat, lon=lon), CATALOG)
    assert candidate.latitude == lat and candidate.longitude == lon
    s, w, n, e = osm.AREAS[locality]
    assert s <= lat <= n and w <= lon <= e
    assert parser().parse_args(["--area", locality]).area == [locality]


def test_regional_query_is_bounded_and_rejects_old_configuration(monkeypatch):
    query = osm.overpass_query(["navi-mumbai"])
    assert query.count('["amenity"=') == 6
    assert "18.93,72.97,19.19,73.18" in query
    with pytest.raises(osm.OsmImportError, match="Unknown"):
        osm.overpass_query(["unknown"])
    monkeypatch.setattr(settings, "STATION_SCOPE_NORTH", 19.0685)
    with pytest.raises(osm.OsmImportError, match="exceeds configured"):
        osm.overpass_query(["navi-mumbai"])


async def test_region_expansion_discovery_and_insert_only_replay(osm_db):
    client, _, _, sessions = osm_db
    data = dataset(*[node(id=800000000 + i, lat=lat, lon=lon,
        tags={"amenity": "fuel", "name": "Synthetic regional station"})
        for i, (lat, lon) in enumerate([(19.1586, 72.9994), (19.045, 73.07),
            (19.018, 73.095), (19.033, 73.105), (19.08, 73.10),
            (18.975, 73.025), (18.9944, 73.1139)])])
    result = await execute_import(sessions, data, areas=["navi-mumbai"], apply=True)
    assert result["executed"]["inserted"] == 7
    assert result["summary"]["updates"] == result["summary"]["skipped"] == 0
    for entry in result["candidates"]:
        detail = await client.get(f'/api/v1/stations/{entry["station_id"]}')
        assert detail.status_code == 200
        assert not detail.json()["is_verified"] and not detail.json()["fuel_types"]
        nearby = await client.get('/api/v1/stations/nearby', params={
            "latitude": entry["latitude"], "longitude": entry["longitude"], "radius_m": 100})
        assert entry["station_id"] in {s["id"] for s in nearby.json()["stations"]}
    for element in data["elements"]:
        element["tags"]["fuel:cng"] = "yes"
    replay = await execute_import(sessions, data, areas=["navi-mumbai"], apply=True)
    assert replay["summary"]["unchanged"] == 7
    assert not any(replay["executed"].values())


async def test_expansion_windows_and_insert_only_replay(osm_db):
    client, _, _, sessions = osm_db
    areas = ["sanpada", "seawoods"]
    first = node(lat=19.067, lon=73.01, tags={"amenity": "fuel"})
    second = node(id=first["id"] + 1, lat=19.013, lon=73.013, tags={"amenity": "charging_station"})
    data = dataset(first, second, node(id=first["id"] + 2, lat=19.04))
    result = await execute_import(sessions, data, areas=areas, apply=True)
    assert result["locality_counts"] == {"sanpada": 1, "seawoods": 1}
    assert result["summary"]["out_of_scope"] == 1 and result["executed"]["inserted"] == 2
    first["tags"]["fuel:cng"] = "yes"
    replay = await execute_import(sessions, data, areas=areas, apply=True)
    assert replay["summary"]["unchanged"] == 2 and not any(replay["executed"].values())
    for entry in result["candidates"]:
        response = await client.get("/api/v1/stations/nearby", params={
            "latitude": entry["latitude"], "longitude": entry["longitude"], "radius_m": 100})
        assert [(s["id"], s["fuel_types"]) for s in response.json()["stations"]] == [(entry["station_id"], [])]


async def test_expansion_admin_can_complete_unknown_offering(osm_db):
    from sqlalchemy.ext.asyncio import AsyncSession
    from app.api.v1.endpoints.operations import StationEdit, edit
    from app.api.v1.endpoints.moderation import FuelAddition, add_fuel
    from app.models import User

    _, _, engine, _ = osm_db
    # Keep endpoint commits inside an outer transaction on the isolated test DB.
    async with engine.connect() as conn, conn.begin() as transaction:
        async with AsyncSession(conn, expire_on_commit=False, join_transaction_mode="create_savepoint") as db:
            admin = User(name="Test", email=f"{uuid.uuid4()}@example.invalid", role="ADMIN")
            db.add(admin)
            data = dataset(node(lat=19.067, lon=73.01, tags={"amenity": "fuel"}))
            plan = await osm.plan_import(db, data, areas=["sanpada"])
            await osm.persist_plan(db, plan)
            sid = uuid.UUID(plan["candidates"][0]["station_id"])
            reason = "Isolated station editor test"
            await edit(sid, StationEdit(name="Test station", brand="", address="", city="Navi Mumbai",
                       state="Maharashtra", country="India", latitude=19.067, longitude=73.01, reason=reason), admin, db)
            await add_fuel(sid, FuelAddition(fuel_type_id=PETROL, reason=reason), admin, db)
            assert (await db.get(FuelStation, sid)).name == "Test station"
            assert (await db.get(StationFuelType, (sid, uuid.UUID(PETROL)))).is_available_product
            assert not await db.scalar(text("SELECT count(*) FROM availability_reports WHERE station_id=:sid"), {"sid": sid})
        await transaction.rollback()
