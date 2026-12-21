"""Bounded OSM extraction, normalization and conservative transactional import.

No live stock, station verification, automatic linking, merging or deletion.
The caller owns the transaction. Planning performs SELECTs only.
"""
from collections import Counter, defaultdict
from dataclasses import asdict, dataclass, field
from datetime import datetime, timezone
import json
import math
import uuid

import httpx
from fastapi import HTTPException
from geoalchemy2.elements import WKTElement
from geoalchemy2.functions import ST_Distance
from sqlalchemy import select, values, column, Float, String, true

from app.core.config import settings
from app.core.geography import OSM_AREAS
from app.models import FuelStation, FuelType, OsmStationSource, StationFuelType
from app.services.station_contributions import check_scope, duplicate_candidates, normalized, point
from app.services.station_facilities import FACILITY_TAG_KEYS

ATTRIBUTION = "© OpenStreetMap contributors — ODbL 1.0"
LICENSE_URL = "https://www.openstreetmap.org/copyright"
ELEMENT_TYPES = ("node", "way", "relation")
# The catalog describes regular petrol as RON 91. Premium entries are branded
# products, so a generic octane grade cannot identify XP95/POWER95/etc.
FUEL_MAP = {"fuel:diesel": "DIESEL", "fuel:cng": "CNG", "fuel:octane_91": "PETROL"}
ADDRESS_KEYS = ("addr:housenumber", "addr:street", "addr:place", "addr:suburb", "addr:city", "addr:postcode")
TAG_KEYS = {"amenity", "name", "brand", "operator", "opening_hours", "network", "capacity", "motorcar", "bicycle", "motorcycle", *ADDRESS_KEYS, *FACILITY_TAG_KEYS}


class OsmImportError(ValueError):
    """Safe message suitable for CLI output (never a database URL)."""


def bounds():
    return [settings.STATION_SCOPE_SOUTH, settings.STATION_SCOPE_WEST,
            settings.STATION_SCOPE_NORTH, settings.STATION_SCOPE_EAST]


# Operational windows around OSM place nodes, south/west/north/east.
AREAS = OSM_AREAS


def overpass_query(areas=()):
    south, west, north, east = bounds()
    if not all(math.isfinite(v) for v in bounds()) or not (-90 <= south < north <= 90 and -180 <= west < east <= 180):
        raise OsmImportError("Invalid configured station boundary")
    if any(a not in AREAS for a in areas):
        raise OsmImportError("Unknown OSM import area")
    boxes = list(dict.fromkeys(AREAS[a] for a in areas)) or [bounds()]
    if any(not (south <= s < n <= north and west <= w < e <= east) for s, w, n, e in boxes):
        raise OsmImportError("Selected import area exceeds configured service envelope; update STATION_SCOPE_* first")
    if "maharashtra" in areas:
        # Select the OSM administrative area, not the rectangular service envelope.
        return ('[out:json][timeout:90][maxsize:33554432];\n'
                'area["ISO3166-2"="IN-MH"]["admin_level"="4"]->.state;\n(\n'
                '  nwr["amenity"="fuel"](area.state);\n'
                '  nwr["amenity"="charging_station"](area.state);\n'
                ');\nout meta center;\nout count;')
    bboxes = [",".join(map(str, box)) for box in boxes]
    return ('[out:json][timeout:25][maxsize:16777216];\n(\n' +
            "\n".join(f'  {t}["amenity"="{kind}"]({bbox});'
                      for bbox in bboxes for kind in ("fuel", "charging_station") for t in ELEMENT_TYPES) +
            '\n);\nout meta center;\nout count;')


def validate_response(data, *, require_count=False):
    if not isinstance(data, dict) or not isinstance(data.get("elements"), list):
        raise OsmImportError("Malformed Overpass response: expected an elements array")
    if data.get("remark") or data.get("error"):
        raise OsmImportError("Overpass reported an error/incomplete result; no import permitted")
    elements = data["elements"]
    counts = [e for e in elements if isinstance(e, dict) and e.get("type") == "count"]
    raw = [e for e in elements if not (isinstance(e, dict) and e.get("type") == "count")]
    if require_count and not counts:
        raise OsmImportError("Missing Overpass completion count; result may be incomplete")
    if counts:
        try:
            if len(counts) != 1 or counts[0] is not elements[-1] or int(counts[0]["tags"]["total"]) != len(raw):
                raise ValueError()
        except (KeyError, TypeError, ValueError):
            raise OsmImportError("Invalid Overpass completion count; result may be incomplete") from None
    return raw


async def fetch_overpass(*, client=None, areas=()):
    """One bounded POST; no retries or endpoint rotation, including on 429/504."""
    query = overpass_query(areas)
    endpoint = settings.OSM_OVERPASS_ENDPOINT
    url = httpx.URL(endpoint)
    if url.scheme != "https" or not url.host or url.username or url.password or url.query:
        raise OsmImportError("Overpass endpoint must be an HTTPS URL without credentials/query")
    if not settings.OSM_USER_AGENT.strip():
        raise OsmImportError("A descriptive OSM User-Agent is required")
    async def request(http):
        try:
            response = await http.post(endpoint, data={"data": query},
                headers={"User-Agent": settings.OSM_USER_AGENT}, timeout=httpx.Timeout(110 if "maharashtra" in areas else 45, connect=10))
            if response.status_code == 429:
                raise OsmImportError("Overpass rate limited (429); retry later manually, respecting Retry-After")
            if response.status_code != 200:
                raise OsmImportError(f"Overpass HTTP {response.status_code}; no data imported")
            if len(response.content) > 20 * 1024 * 1024:
                raise OsmImportError("Overpass response exceeds the small pilot limit")
            data = response.json()
        except OsmImportError:
            raise
        except httpx.TimeoutException:
            raise OsmImportError("Overpass request timed out; no data imported") from None
        except httpx.HTTPError:
            raise OsmImportError("Overpass network request failed; no data imported") from None
        except (ValueError, UnicodeError):
            raise OsmImportError("Overpass returned invalid JSON; no data imported") from None
        validate_response(data, require_count=True)
        data["octane_retrieval"] = dict(retrieved_at=datetime.now(timezone.utc).isoformat(),
            endpoint=endpoint, query=query, bbox=bounds(), areas=list(areas), attribution=ATTRIBUTION, license=LICENSE_URL)
        return data
    if client is not None:
        return await request(client)
    async with httpx.AsyncClient(follow_redirects=False) as http:
        return await request(http)


def clean(value):
    return " ".join(value.split()) if isinstance(value, str) else ""


def fuel_mapping(tags, catalog):
    codes, issues = set(), {}
    for key, value in sorted(tags.items()):
        if not key.startswith("fuel:"):
            continue
        affirmative = value.casefold() in {"yes", "true", "1"}
        if value.casefold() in {"no", "false", "0"}:
            continue
        code = FUEL_MAP.get(key)
        if affirmative and code in catalog:
            codes.add(code)
        else:
            issues[key] = dict(value=value, reason=("unsupported or ambiguous product/grade" if affirmative
                else "unrecognized affirmative value") if not code else "inactive/missing catalog code or ambiguous value")
    # A generic charger gives no evidence of its AC/DC product.
    for socket, code in (("socket:type2_combo", "EV_FAST_DC"), ("socket:type2", "EV_SLOW_AC")):
        value = tags.get(socket, "").casefold()
        if code in catalog and (value == "yes" or (value.isdecimal() and value.strip("0"))):
            codes.add(code)
    return sorted(codes), issues


@dataclass
class Candidate:
    element_type: str
    element_id: int
    name: str
    brand: str
    operator: str
    address: str
    latitude: float
    longitude: float
    version: int | None
    modified_at: str | None
    tags: dict
    fuel_codes: list
    fuel_issues: dict
    warnings: list = field(default_factory=list)
    localities: list = field(default_factory=list)

    @property
    def identity(self):
        return f"{self.element_type}/{self.element_id}"


def normalize_element(element, catalog):
    if not isinstance(element, dict) or element.get("type") not in ELEMENT_TYPES:
        raise OsmImportError("Invalid OSM element type")
    osm_id = element.get("id")
    if type(osm_id) is not int or not 0 < osm_id <= 9223372036854775807:
        raise OsmImportError("Invalid OSM element ID")
    tags = element.get("tags")
    if not isinstance(tags, dict) or any(not isinstance(k, str) or not isinstance(v, str) for k, v in tags.items()):
        raise OsmImportError("Invalid/missing OSM tags")
    tags = {k: clean(v) for k, v in tags.items() if k in TAG_KEYS or k.startswith(("fuel:", "socket:")) or k in {"name:en", "access", "fee", "branch"}}
    if tags.get("amenity") not in {"fuel", "charging_station"}:
        raise OsmImportError("Unsupported station amenity")
    position = element if element["type"] == "node" else element.get("center")
    if not isinstance(position, dict):
        raise OsmImportError("Missing representative coordinates")
    lat, lon = position.get("lat"), position.get("lon")
    if any(type(v) not in (int, float) or not math.isfinite(v) for v in (lat, lon)) or not (-90 <= lat <= 90 and -180 <= lon <= 180):
        raise OsmImportError("Invalid geographic coordinates")
    try:
        check_scope(lat, lon)
    except HTTPException:
        raise OsmImportError("OUT_OF_SCOPE: outside configured service envelope") from None
    brand, operator = tags.get("brand", ""), tags.get("operator", "")
    name = tags.get("name") or tags.get("name:en") or brand or operator or (
        "Unnamed EV charging station (OpenStreetMap)" if tags.get('amenity')=='charging_station' else "Unnamed fuel station (OpenStreetMap)")
    address = ", ".join(dict.fromkeys(tags[k] for k in ADDRESS_KEYS if tags.get(k)))
    warnings = []
    # Retain original tags in provenance, but do not overflow existing columns.
    if len(name) > 255 or len(operator or brand) > 128:
        warnings.append("Display name/operator shortened to existing schema limit; source value retained")
    version = element.get("version")
    if version is not None and (type(version) is not int or not 0 < version <= 2147483647):
        raise OsmImportError("Invalid optional OSM version")
    timestamp = element.get("timestamp")
    if timestamp is not None:
        try:
            parsed = datetime.fromisoformat(timestamp.replace("Z", "+00:00"))
            if parsed.tzinfo is None:
                raise ValueError()
            timestamp = parsed.astimezone(timezone.utc).isoformat()
        except (ValueError, TypeError, AttributeError):
            raise OsmImportError("Invalid optional OSM timestamp") from None
    codes, issues = fuel_mapping(tags, catalog)
    return Candidate(element["type"], osm_id, name[:255], brand, operator, address,
                     lat, lon, version, timestamp, tags, codes, issues, warnings)


async def plan_import(db, data, *, areas=(), ev_only=False):
    raw = validate_response(data, require_count=bool(data.get("octane_retrieval")) if isinstance(data, dict) else False)
    if ev_only:
        raw = [e for e in raw if isinstance(e, dict) and isinstance(e.get('tags'), dict)
               and e['tags'].get('amenity') == 'charging_station']
    catalog = {f.code: f.id for f in (await db.scalars(select(FuelType).where(FuelType.is_active.is_(True)))).all()}
    report = dict(source="OpenStreetMap", attribution=ATTRIBUTION, license=LICENSE_URL,
        generated_at=datetime.now(timezone.utc).isoformat(), retrieval=data.get("octane_retrieval"),
        osm_base=data.get("osm3s", {}).get("timestamp_osm_base") if isinstance(data.get("osm3s"), dict) else None,
        bbox=bounds(), areas={a: AREAS[a] for a in areas}, scope_limitation="Approximate development rectangle, not an administrative boundary",
        raw_elements=len(raw), invalid=[], candidates=[], seed_review=[], status="planned", applied=False)
    candidates = []
    for index, element in enumerate(raw):
        try:
            candidate = normalize_element(element, catalog)
            candidate.localities = [a for a in areas for s, w, n, e in [AREAS[a]]
                                    if s <= candidate.latitude <= n and w <= candidate.longitude <= e]
            if areas and not candidate.localities:
                raise OsmImportError(f"OUT_OF_SCOPE: {candidate.identity} outside selected localities")
            candidates.append(candidate)
        except OsmImportError as error:
            report["invalid"].append(dict(index=index, reason=str(error)))
    identities = Counter(c.identity for c in candidates)
    # Compare *every* valid input before any decision or insert; order independent.
    # PostGIS geography uses the same metres and radii as community duplicates.
    overlaps = {c.identity: [] for c in candidates}
    # Grid prefilter bounds the number of exact PostGIS comparisons; the former
    # all-pairs loop issued N*(N-1)/2 database requests for a statewide import.
    latitude_step = settings.STATION_DUPLICATE_REVIEW_M / 110000
    max_latitude = max((abs(c.latitude) for c in candidates), default=0)
    longitude_step = latitude_step / max(math.cos(math.radians(max_latitude)), 0.000001)
    cells = defaultdict(list)
    for candidate in candidates:
        x, y = math.floor(candidate.longitude/longitude_step), math.floor(candidate.latitude/latitude_step)
        neighbors = [other for dx in (-1,0,1) for dy in (-1,0,1) for other in cells[x+dx,y+dy]]
        for other in neighbors:
            if candidate.identity == other.identity:
                continue
            distance = await db.scalar(select(ST_Distance(point(candidate.latitude, candidate.longitude),
                point(other.latitude, other.longitude))))
            if distance <= settings.STATION_DUPLICATE_REVIEW_M:
                match = bool(normalized(candidate.name)) and normalized(candidate.name) == normalized(other.name)
                for a, b in ((candidate, other), (other, candidate)):
                    overlaps[a.identity].append(dict(identity=b.identity, distance_m=round(distance, 2), name_matches=match,
                        brand_matches=bool(a.brand) and normalized(a.brand) == normalized(b.brand),
                        operator_matches=bool(a.operator) and normalized(a.operator) == normalized(b.operator),
                        address_matches=bool(a.address) and normalized(a.address) == normalized(b.address)))
        cells[x,y].append(candidate)
    for c in sorted(candidates, key=lambda c: (c.element_type, c.element_id)):
        entry = asdict(c) | dict(identity=c.identity, action="insert", reason="No external identity or spatial conflict",
            station_id=None, verification_status="COMMUNITY_ADDED", is_verified=False,
            nearby=[], input_overlaps=overlaps[c.identity], new_fuel_codes=c.fuel_codes, source_changed=False)
        source = await db.get(OsmStationSource, (c.element_type, c.element_id))
        if identities[c.identity] > 1:
            entry.update(action="conflict", reason="Repeated identity in input; review conflicting source elements")
        elif source:
            station = await db.get(FuelStation, source.station_id)
            entry.update(station_id=str(source.station_id), verification_status=station.verification_status,
                is_verified=station.is_verified, action="unchanged", reason="Exact OSM identity; station fields protected")
            if areas:  # Expansion is strictly append-only, including on later reruns.
                entry["new_fuel_codes"] = []
                report["candidates"].append(entry)
                continue
            previous_time = source.modified_at
            incoming_time = datetime.fromisoformat(c.modified_at) if c.modified_at else None
            stale = ((source.version is not None and (c.version is None or c.version < source.version)) or
                     (previous_time is not None and (incoming_time is None or incoming_time < previous_time)))
            existing = set((await db.scalars(select(StationFuelType.fuel_type_id).where(
                StationFuelType.station_id == station.id))).all())
            # Do not alter product decisions for independently verified/community rows.
            entry["new_fuel_codes"] = [code for code in c.fuel_codes if catalog[code] not in existing] if (
                station.source == "OSM" and station.created_by is None and not station.is_verified
                and station.verification_status == "COMMUNITY_ADDED" and not stale) else []
            entry["source_changed"] = not stale and (source.tags != c.tags or source.version != c.version or
                (source.modified_at.isoformat() if source.modified_at else None) != c.modified_at)
            if stale:
                entry["reason"] = "Older/incomplete source revision ignored; no changes"
            elif entry["new_fuel_codes"] or entry["source_changed"]:
                entry["action"] = "update"
                entry["reason"] = "Update selected source provenance/add missing fuels only; station fields protected"
        else:
            nearby = await duplicate_candidates(db, c.latitude, c.longitude, c.name, c.operator or c.brand)
            if ev_only and nearby:
                # An explicitly mapped charger next to an OSM fuel station is a
                # separate amenity, not evidence that either record is duplicate.
                # Unknown/community/verified rows and any existing EV still block.
                from app.services.ev_charging import ev_sql
                from sqlalchemy import text
                fuel_query = select(FuelStation.id).join(OsmStationSource,
                    OsmStationSource.station_id == FuelStation.id).where(
                    FuelStation.id.in_([n.id for n in nearby]), FuelStation.source=='OSM',
                    FuelStation.created_by.is_(None), FuelStation.is_verified.is_(False),
                    OsmStationSource.tags['amenity'].astext=='fuel',
                    text('NOT ' + ev_sql('fuel_stations')))
                known_fuel = set((await db.scalars(fuel_query)).all())
                entry['separate_fuel_neighbors'] = [str(n.id) for n in nearby if n.id in known_fuel]
                nearby = [n for n in nearby if n.id not in known_fuel]
            entry["nearby"] = [n.model_dump(mode="json") | dict(
                address_matches=bool(c.address) and normalized(c.address) == normalized(n.address),
                proposed_association=n.blocks_creation) for n in nearby]
            if nearby or overlaps[c.identity]:
                entry.update(action="conflict", reason="Potential duplicate; explicit reviewed linking/distinction required")
        report["candidates"].append(entry)
    seeds = (await db.scalars(select(FuelStation).where(FuelStation.source == "SEED").order_by(FuelStation.id))).all()
    for seed in seeds:
        matches = []
        comparisons = []
        distances = {}
        for start in range(0,len(candidates),1000):
            points = values(column('identity', String),column('latitude', Float),column('longitude', Float)).data(
                [(c.identity,c.latitude,c.longitude) for c in candidates[start:start+1000]]).alias('incoming_points')
            distances.update(dict((await db.execute(select(points.c.identity,
                ST_Distance(FuelStation.location,point(points.c.latitude,points.c.longitude)))
                .select_from(points.join(FuelStation.__table__,true())).where(FuelStation.id==seed.id))).all()))
        for c in candidates:
            distance = distances[c.identity]
            comparisons.append(dict(identity=c.identity, distance_m=round(distance, 2),
                name_matches=normalized(seed.name) == normalized(c.name),
                brand_or_operator_matches=bool(normalized(seed.operator)) and normalized(seed.operator) in {
                    normalized(c.brand), normalized(c.operator)}))
            if distance <= settings.STATION_DUPLICATE_REVIEW_M or (normalized(seed.operator) in {
                normalized(c.brand), normalized(c.operator)} and normalized(seed.operator)):
                matches.append(dict(identity=c.identity, distance_m=round(distance, 2), name_matches=normalized(seed.name) == normalized(c.name)))
        report["seed_review"].append(dict(station_id=str(seed.id), name=seed.name, matches=matches,
            nearest_candidates=sorted(comparisons, key=lambda row: row["distance_m"])[:3],
            assessment="Development example; physical identity unresolved. Retained without changes."))
    summarize(report)
    return report


def summarize(report):
    actions = Counter(e["action"] for e in report["candidates"])
    report["locality_counts"] = {a: sum(a in c["localities"] for c in report["candidates"])
                                 for a in report["areas"]}
    report["summary"] = dict(raw_elements=report["raw_elements"], valid_candidates=len(report["candidates"]),
        malformed_or_invalid=sum(not e["reason"].startswith("OUT_OF_SCOPE") for e in report["invalid"]),
        out_of_scope=sum(e["reason"].startswith("OUT_OF_SCOPE") for e in report["invalid"]),
        inserts=actions["insert"], updates=actions["update"], unchanged=actions["unchanged"],
        already_imported=sum(e["station_id"] is not None for e in report["candidates"]),
        skipped=actions["conflict"] + len(report["invalid"]), unresolved_conflicts=actions["conflict"],
        potential_duplicates=sum(bool(e["nearby"] or e["input_overlaps"]) for e in report["candidates"]),
        without_known_fuels=sum(not e["fuel_codes"] for e in report["candidates"]),
        mapped_fuel_associations=sum(len(e["fuel_codes"]) for e in report["candidates"]),
        new_fuel_associations=sum(len(e["new_fuel_codes"]) for e in report["candidates"] if e["action"] in {"insert", "update"}))


async def persist_plan(db, report):
    """Only accepts a plan made in the caller's current transaction; never commits."""
    catalog = {f.code: f.id for f in (await db.scalars(select(FuelType).where(FuelType.is_active.is_(True)))).all()}
    now = datetime.now(timezone.utc)
    for entry in report["candidates"]:
        if entry["action"] not in {"insert", "update"}:
            continue
        if entry["action"] == "insert":
            station = FuelStation(id=uuid.uuid4(), name=entry["name"],
                operator=(entry["operator"] or entry["brand"])[:128], address=entry["address"],
                city=entry["tags"].get("addr:city", "")[:100], state="", country="",
                postal_code=entry["tags"].get("addr:postcode", "")[:20] or None,
                location=WKTElement(f'POINT({entry["longitude"]} {entry["latitude"]})', srid=4326),
                source="OSM", created_by=None, is_verified=False, verification_status="COMMUNITY_ADDED")
            db.add(station)
            await db.flush()
            entry["station_id"] = str(station.id)
            source = OsmStationSource(element_type=entry["element_type"], element_id=entry["element_id"], station_id=station.id)
            db.add(source)
        else:
            source = await db.get(OsmStationSource, (entry["element_type"], entry["element_id"]))
        if entry["action"] == "insert" or entry["source_changed"]:
            source.version = entry["version"]
            source.modified_at = datetime.fromisoformat(entry["modified_at"]) if entry["modified_at"] else None
            source.tags = entry["tags"]
            source.imported_at = now
        for code in entry["new_fuel_codes"]:
            db.add(StationFuelType(station_id=uuid.UUID(entry["station_id"]), fuel_type_id=catalog[code]))
    await db.flush()


def markdown_report(report):
    def safe(value):
        return str(value if value is not None else "").replace("|", "\\|").replace("\n", " ").replace("\r", " ")
    lines = ["# Octane OpenStreetMap import report", "", f'Status: **{report["status"]}**. Applied: **{report["applied"]}**.', "",
        f"{ATTRIBUTION}. [Source and license]({LICENSE_URL}).", "",
        f'Generated: {report["generated_at"]}. Retrieval: {json.dumps(report["retrieval"], ensure_ascii=False)}', "",
        f'Configured bbox (south, west, north, east): {report["bbox"]}. {report["scope_limitation"]}.', "",
        f'Locality windows: {report["areas"]}. Counts: {report["locality_counts"]}.', "",
        "OSM mapping does not establish physical existence, verification or current fuel stock. Way/relation centers may differ from entrances.", "",
        "| Metric | Count |", "|---|---:|", *[f"| {k} | {v} |" for k, v in report["summary"].items()], "",
        "## Candidate decisions", "", "| Identity | Name / brand / operator | Coordinates / address | Fuels | Action / reason |", "|---|---|---|---|---|"]
    for e in report["candidates"]:
        lines.append(f'| {e["identity"]} | {safe(e["name"])} / {safe(e["brand"])} / {safe(e["operator"])} | {e["latitude"]}, {e["longitude"]}; {safe(e["address"])} | {safe(", ".join(e["fuel_codes"]) or "Unknown offerings")} | {e["action"]}: {safe(e["reason"])} |')
    lines.extend(["", "## Candidate details", ""])
    for e in report["candidates"]:
        lines.extend(["", f'Provenance/trust for {e["identity"]}: {e["verification_status"]}, is_verified={e["is_verified"]}; station UUID={e["station_id"]}.', ""])
        for key in ("nearby", "input_overlaps", "fuel_issues", "warnings"):
            if e[key]:
                lines.extend([f'{key}: `{json.dumps(e[key], ensure_ascii=False)}`', ""])
    lines.extend(["## Rejected elements", "", "```json", json.dumps(report["invalid"], indent=2), "```", "",
        "## Existing seed review", "", "```json", json.dumps(report["seed_review"], indent=2, ensure_ascii=False), "```", "",
        "No seeds were deleted, linked, replaced or verified. Confirm physical identity and relationships before proposing cleanup; explicit user approval is required.", ""])
    return "\n".join(lines)
