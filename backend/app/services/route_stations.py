"""Read-only public stations near a route. No extra routing API or trip storage."""
from sqlalchemy import text
from sqlalchemy.exc import SQLAlchemyError
from app.core.config import settings
from app.schemas.directions import RouteStations, TripStation
from app.services.ev_charging import ev_sql, clean, charging_metadata, positive
from app.services.external_ev import public_directory_sql
from app.services.station_discovery import utc_now
from app.services.directions import pair_distance
from app.services.energy_prices import charging_price

MAX_STOPS = 2000
CORRIDOR_M = 1000


def station_query():
    return text(f"""WITH line AS MATERIALIZED (
      SELECT ST_Force2D(measured) AS geom,measured FROM
        (SELECT ST_GeomFromText(:measured,4326) AS measured) g
    ), candidates AS MATERIALIZED (
      SELECT s.id,s.name,s.operator,s.address,s.source,s.location,{ev_sql('s')} AS is_ev,
        ST_InterpolatePoint(line.measured,s.location::geometry)/:length AS position,
        ST_Distance(s.location,line.geom::geography) AS offset_m
      FROM fuel_stations s CROSS JOIN line
      WHERE s.active AND s.id<>:destination AND {public_directory_sql('s')}
        AND ST_Y(s.location::geometry) BETWEEN :south AND :north
        AND ST_X(s.location::geometry) BETWEEN :west AND :east
        AND ST_DWithin(s.location,line.geom::geography,:corridor)
    ), stops AS (
      SELECT c.id,c.name,c.operator AS brand,left(c.address,240) AS address,c.source,c.is_ev,
        (NOT c.is_ev OR EXISTS(SELECT 1 FROM osm_station_sources f WHERE f.station_id=c.id AND f.tags->>'amenity'='fuel')
          OR EXISTS(SELECT 1 FROM station_fuel_types sf JOIN fuel_types ft ON ft.id=sf.fuel_type_id
            WHERE sf.station_id=c.id AND sf.is_available_product AND ft.is_active AND ft.category<>'ELECTRIC')) AS is_fuel,
        ST_Y(c.location::geometry) AS latitude,ST_X(c.location::geometry) AS longitude,c.offset_m,
        c.position AS route_fraction
      FROM candidates c WHERE c.position>0 AND c.position<1
    ) SELECT *,
      (SELECT coalesce(jsonb_agg(os.tags),'[]'::jsonb) FROM osm_station_sources os WHERE os.station_id=stops.id) AS planning_tags,
      (SELECT coalesce(jsonb_agg(DISTINCT CASE WHEN ft.category='ELECTRIC' THEN 'ELECTRIC' ELSE ft.code END),'[]'::jsonb)
        FROM station_fuel_types sf JOIN fuel_types ft ON ft.id=sf.fuel_type_id
        WHERE sf.station_id=stops.id AND sf.is_available_product AND ft.is_active) AS planning_fuels,
      count(*) OVER() AS total_count FROM stops
      ORDER BY route_fraction,id LIMIT :maximum""")


async def route_stations(db, route):
    now = utc_now()
    if route.distance_m <= 1 or len(set(route.coordinates)) < 2:
        return RouteStations(available=True,evaluated_at=now)
    try:
        # Measures use the same cumulative spherical distances as mobile GPS
        # progress. Compute them once, not a whole geographic prefix per station.
        measured,length = measured_geometry(route.coordinates)
        if length<=1:
            return RouteStations(available=True,evaluated_at=now)
        params = dict(measured=measured,length=length,
            destination=route.station_id,south=settings.STATION_SCOPE_SOUTH,north=settings.STATION_SCOPE_NORTH,
            west=settings.STATION_SCOPE_WEST,east=settings.STATION_SCOPE_EAST,corridor=CORRIDOR_M,maximum=MAX_STOPS)
        # Optional station discovery cannot abort a usable road route. The
        # savepoint restores both the transaction and its timeout after failure.
        async with db.begin_nested():
            previous = await db.scalar(text("SELECT current_setting('statement_timeout')"))
            await db.execute(text("SELECT set_config('statement_timeout','2000',true)"))
            rows = (await db.execute(station_query(),params)).mappings().all()
            await db.execute(text("SELECT set_config('statement_timeout',:previous,true)"),dict(previous=previous))
        items = [TripStation(**{k:v for k,v in row.items() if k not in {'total_count','planning_tags','planning_fuels'}},
            **planning_metadata(row['planning_tags'], row['planning_fuels'], row['id'])).model_copy(update={
            'name':clean(row['name'],255) or 'Mapped station', 'brand':clean(row['brand'],128) or '',
            'address':clean(row['address'],240) or ''}) for row in rows]
        count = rows[0]['total_count'] if rows else 0
        return RouteStations(available=True,evaluated_at=now,items=items,total_count=count,truncated=count>len(items))
    except (SQLAlchemyError, ValueError):
        # Never log the bound route geometry or turn an outage into "no stops".
        return RouteStations(available=False,evaluated_at=now)


def planning_metadata(tags, categories, station_id):
    """Explicit mapped products only: generic fuel sites never imply CNG/diesel."""
    fuels = set(categories or []) & {'PETROL', 'DIESEL', 'CNG', 'LPG', 'ELECTRIC'}
    for category, keys in {'PETROL': ('fuel:octane_91', 'fuel:octane_92', 'fuel:octane_95', 'fuel:octane_98'),
                           'DIESEL': ('fuel:diesel',), 'CNG': ('fuel:cng',), 'LPG': ('fuel:lpg',)}.items():
        if any(positive(t.get(k)) for t in tags or [] for k in keys):
            # Contradictory source tags do not establish compatibility.
            if not any(str(t.get(k, '')).lower() in {'no', '0', 'false'} for t in tags or [] for k in keys):
                fuels.add(category)
    charging = charging_metadata([{'tags': t} for t in tags or []], 'ELECTRIC' in fuels, station_id)
    if charging['is_ev']:
        fuels.add('ELECTRIC')
    codes = sorted({c['code'] for c in (charging['charging'] or {}).get('connectors', [])})
    result = dict(fuel_categories=sorted(fuels), connector_codes=codes)
    price = charging_price(charging['charging'])
    if price is not None: result['charging_price'] = price
    return result


def measured_geometry(points):
    length=0.0
    vertices=[]
    for i,point in enumerate(points):
        if i: length+=pair_distance(points[i-1],point)
        vertices.append(f'{point[0]} {point[1]} {length}')
    return 'LINESTRING M ('+','.join(vertices)+')',length
