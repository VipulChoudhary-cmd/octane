"""Bounded map reads: indexed geographic window, server clusters, exact counts.

No full-state station payload is sent to a client. At most 200 station details
or 81 aligned grid cells are returned, regardless of database size.
"""
import math
from datetime import timedelta

from fastapi import HTTPException
from sqlalchemy import text

from app.core.config import settings
from app.schemas.station import MapCluster, MapStationsResponse, NearbyStationResponse, UserLocation
from app.services.contribution_history import station_fuels
from app.services.station_discovery import utc_now
from app.services.ev_charging import ev_sql, charging_metadata
from app.services.external_ev import public_directory_sql


async def map_stations(db, *, south, west, north, east, zoom, fuel_ids=(), hide_unavailable=False, ev_only=False):
    if south >= north or west >= east:
        raise HTTPException(422, "Map bounds must have ordered south/north and west/east values")
    now = utc_now()
    ids = sorted(set(fuel_ids))
    if ids:
        valid = await db.scalar(text("SELECT count(*) FROM fuel_types WHERE id=ANY(CAST(:ids AS uuid[])) AND is_active"), {"ids": ids})
        if valid != len(ids):
            raise HTTPException(422, "Select only supported, active fuel identifiers")
    p = dict(south=max(south, settings.STATION_SCOPE_SOUTH), north=min(north, settings.STATION_SCOPE_NORTH),
             west=max(west, settings.STATION_SCOPE_WEST), east=min(east, settings.STATION_SCOPE_EAST),
             ss=settings.STATION_SCOPE_SOUTH, sn=settings.STATION_SCOPE_NORTH,
             sw=settings.STATION_SCOPE_WEST, se=settings.STATION_SCOPE_EAST,
             ids=ids, now=now, oldest=now-timedelta(hours=settings.FRESHNESS_STALE_HOURS))
    scope = "s.active AND ST_Y(s.location::geometry) BETWEEN :ss AND :sn AND ST_X(s.location::geometry) BETWEEN :sw AND :se"
    scope += ' AND ' + public_directory_sql('s')
    # Keep the indexed geography column unwrapped; exact coordinate checks follow
    # the geography index's bounding-box prefilter.
    window = (scope + " AND s.location && CAST(ST_MakeEnvelope(:west,:south,:east,:north,4326) AS geography)"
              " AND ST_Y(s.location::geometry) BETWEEN :south AND :north"
              " AND ST_X(s.location::geometry) BETWEEN :west AND :east")
    fuels = "o.station_id=s.id AND o.is_available_product" + (" AND o.fuel_type_id=ANY(CAST(:ids AS uuid[]))" if ids else "")
    if ev_only:
        window += ' AND ' + ev_sql('s')
    if ids:
        window += f" AND EXISTS(SELECT 1 FROM station_fuel_types o WHERE {fuels})"
    if hide_unavailable:
        window += (f" AND (NOT EXISTS(SELECT 1 FROM station_fuel_types o WHERE {fuels}) OR EXISTS("
                   "SELECT 1 FROM station_fuel_types o LEFT JOIN station_current_availability c "
                   "ON c.station_id=o.station_id AND c.fuel_type_id=o.fuel_type_id "
                   "AND c.report_verification IN ('VERIFIED','POSSIBLE','ADMIN') "
                   f"WHERE {fuels} AND (coalesce(c.fuel_status,'UNKNOWN')<>'UNAVAILABLE' "
                   "OR c.reported_at IS NULL OR c.reported_at>:now OR c.reported_at<:oldest)))")
    inside = p['south'] < p['north'] and p['west'] < p['east']
    area_sql = f"(SELECT count(*) FROM fuel_stations s WHERE {window})" if inside else '0'
    counts = (await db.execute(text(f"SELECT (SELECT count(*) FROM fuel_stations s WHERE {scope}) AS total, {area_sql} AS matched, (SELECT count(*) FROM fuel_stations s WHERE {scope} AND {ev_sql('s')}) AS ev_total"),p)).one()
    total = counts.total
    result = MapStationsResponse(user_location=UserLocation(latitude=(south+north)/2, longitude=(west+east)/2),
        radius_m=0, stations=[], coverage_total=total, ev_coverage_total=counts.ev_total, area_count=0, clusters=[], bounds=[south,west,north,east],
        evaluated_at=now, freshness_policy={"fresh_minutes":settings.FRESHNESS_FRESH_MINUTES,
        "recent_hours":settings.FRESHNESS_RECENT_HOURS,"stale_hours":settings.FRESHNESS_STALE_HOURS},
        max_radius_m=settings.MAX_SEARCH_RADIUS_M, default_radius_m=settings.DEFAULT_SEARCH_RADIUS_M)
    if not inside:
        return result
    result.area_count = counts.matched
    if result.area_count == 0:
        return result
    grouped = result.area_count > 200 or zoom < 12
    if grouped:
        span = max(p['east']-p['west'],p['north']-p['south'])
        # A global grid avoids shifting every group when the camera moves. Each
        # axis spans at most eight cells (+ one edge cell), hence <=81 groups.
        level = max(0, min(26, math.floor(math.log2(360/span))+2))
        p['cell'] = 360/(2**level)
        groups = (await db.execute(text(f"""SELECT floor((ST_X(s.location::geometry)+180)/:cell)::bigint AS x,
            floor((ST_Y(s.location::geometry)+90)/:cell)::bigint AS y,
            count(*) AS count,avg(ST_Y(s.location::geometry)) AS latitude,
            avg(ST_X(s.location::geometry)) AS longitude
            FROM fuel_stations s WHERE {window} GROUP BY x,y ORDER BY x,y"""), p)).mappings().all()
        for g in groups:
            # Include one-station cells as groups until street zoom. This keeps
            # overview reads to two database round trips and avoids loading fuel
            # details for a scattered singleton hundreds of kilometres away.
            result.clusters.append(MapCluster(id=f"{level}:{g['x']}:{g['y']}", latitude=g['latitude'],
                longitude=g['longitude'], count=g['count']))
    rows = []
    if not grouped:
        rows = (await db.execute(text(f"""SELECT s.id,s.name,s.operator AS brand,s.address,s.city AS locality,
            s.verification_status,s.is_verified,s.source,
            (SELECT jsonb_agg(ecs.tags) FROM osm_station_sources ecs WHERE ecs.station_id=s.id) AS charging_tags,
            ST_Y(s.location::geometry) AS latitude,
            ST_X(s.location::geometry) AS longitude FROM fuel_stations s WHERE {window} ORDER BY s.id LIMIT 200"""),p)).mappings().all()
    offerings = await station_fuels(db, [r['id'] for r in rows], now)
    result.stations = [NearbyStationResponse(**{k:v for k,v in r.items() if k!='charging_tags'}, distance_m=0,
        fuel_types=offerings[r['id']], **charging_metadata([dict(tags=t) for t in r['charging_tags'] or []],
            any(f.category=='ELECTRIC' for f in offerings[r['id']]),r['id'])) for r in rows]
    return result
