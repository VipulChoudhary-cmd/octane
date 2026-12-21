"""Small non-commercial routing proxy with shared PostgreSQL rate gating.

The global advisory transaction lock is held through the upstream request.
Waiting at least 1.05 s BEFORE dispatch also preserves the provider's 1 rps
limit when clients cancel requests or deployment instances briefly overlap.
No upstream retry, endpoint rotation, location logging or durable trip storage.
"""
import asyncio
from collections import OrderedDict
import math
import logging
import time
from datetime import datetime, timezone
from email.utils import parsedate_to_datetime
from urllib.parse import urlsplit

from fastapi import HTTPException
import httpx
from pydantic import ValidationError
from sqlalchemy import text

from app.core.config import settings
from app.schemas.directions import DirectionsOrigin, DirectionsPreview, NavigationStep

GATE_KEY = 0x4F435452
_cache = OrderedDict()
_cooldown_until = 0.0
# HTTPX/core INFO/DEBUG messages include URL paths, which contain coordinates.
logging.getLogger('httpx').setLevel(logging.WARNING)
logging.getLogger('httpcore').setLevel(logging.WARNING)


def distance_m(a, b):
    lat1, lat2 = math.radians(a.latitude), math.radians(b.latitude)
    dlat, dlon = lat2-lat1, math.radians(b.longitude-a.longitude)
    value = math.sin(dlat/2)**2 + math.cos(lat1)*math.cos(lat2)*math.sin(dlon/2)**2
    return 6371000 * 2 * math.asin(math.sqrt(min(1, value)))


def validated_points(points, minimum=1):
    if not isinstance(points, list) or not minimum <= len(points) <= 20000:
        raise ValueError()
    for pair in points:
        if not isinstance(pair, list) or len(pair) != 2:
            raise ValueError()
        lon, lat = pair
        if (type(lon) not in (int, float) or type(lat) not in (int, float)
                or not math.isfinite(lon) or not math.isfinite(lat)
                or not -180 <= lon <= 180 or not -90 <= lat <= 90):
            raise ValueError()
    return points


def pair_distance(a, b):
    return distance_m(DirectionsOrigin(latitude=a[1], longitude=a[0]),
                      DirectionsOrigin(latitude=b[1], longitude=b[0]))


def instruction(step):
    maneuver = step['maneuver']
    kind, modifier = maneuver['type'], maneuver.get('modifier', '')
    if not isinstance(kind, str) or len(kind) > 40:
        raise ValueError()
    if modifier not in {'', 'uturn', 'sharp right', 'right', 'slight right',
                         'straight', 'slight left', 'left', 'sharp left'}:
        raise ValueError()
    name = step.get('name', '')
    if not isinstance(name, str):
        raise ValueError()
    name = ' '.join(''.join(c for c in name if c.isprintable()).split())[:100]
    road = f' onto {name}' if name else ''
    direction = modifier.replace('sharp ', 'sharply ').replace('slight ', 'slightly ')
    if kind == 'depart':
        message = 'Follow the highlighted route' + (f' on {name}' if name else '')
    elif kind == 'arrive':
        message = 'Route complete. Check the station entrance'
    elif modifier == 'uturn':
        message = 'Make a U-turn when permitted' + road
    elif kind in {'roundabout', 'rotary'}:
        exit_number = maneuver.get('exit')
        if exit_number is not None and (type(exit_number) is not int or not 1 <= exit_number <= 99):
            raise ValueError()
        message = ('At the roundabout, take exit ' + str(exit_number) if exit_number
                   else 'Enter the roundabout and follow the highlighted route') + road
    elif kind in {'exit roundabout', 'exit rotary'}:
        message = 'Exit the roundabout' + road
    elif kind == 'fork':
        message = 'At the fork, keep ' + (direction or 'on the highlighted route') + road
    elif kind == 'merge':
        message = 'Merge' + (f' {direction}' if direction else '') + road
    elif kind in {'on ramp', 'off ramp', 'ramp'}:
        message = ('Take the exit' if kind == 'off ramp' else 'Take the ramp') + (f' {direction}' if direction else '') + road
    elif kind in {'new name', 'continue', 'notification'} or modifier == 'straight':
        message = 'Continue' + (f' {direction}' if direction and direction != 'straight' else ' straight') + road
    else:
        message = ('Turn ' + direction if direction else 'Follow the highlighted route') + road
    return message, kind, modifier


def navigation_geometry(route):
    # Step geometries are unsimplified even when the overview is simplified.
    # Index maneuvers into that same polyline so guidance/progress cannot drift.
    legs = route.get('legs')
    if legs is None:
        return validated_points(route['geometry']['coordinates'], 2), []
    if not isinstance(legs, list) or len(legs) != 1:
        raise ValueError()
    raw = legs[0]['steps']
    if not isinstance(raw, list) or not 2 <= len(raw) <= 2000:
        raise ValueError()
    points, steps = [], []
    for step in raw:
        if step['mode'] not in {'driving', 'ferry'} or step['geometry']['type'] != 'LineString':
            raise ValueError()
        geometry = validated_points(step['geometry']['coordinates'])
        # OSRM's zero-length arrival geometry normally repeats its endpoint.
        # Collapse consecutive duplicates before assigning maneuver indices.
        geometry = [pair for i, pair in enumerate(geometry) if i == 0 or pair != geometry[i-1]]
        maneuver_point = validated_points([step['maneuver']['location']])[0]
        if pair_distance(maneuver_point, geometry[0]) > 15:
            raise ValueError()
        if points:
            if pair_distance(points[-1], geometry[0]) > 5:
                raise ValueError()
            if points[-1] == geometry[0]:
                index = len(points)-1
                points.extend(geometry[1:])
            else:
                index = len(points)
                points.extend(geometry)
        else:
            index = 0
            points.extend(geometry)
        if len(points) > 20000:
            raise ValueError()
        message, kind, modifier = instruction(step)
        steps.append(NavigationStep(instruction=message, maneuver_type=kind,
            modifier=modifier, point_index=index,
            distance_m=step['distance'], duration_s=step['duration']))
    if (len(points) < 2 or steps[0].maneuver_type != 'depart'
            or steps[-1].maneuver_type != 'arrive'
            or steps[-1].point_index != len(points)-1):
        raise ValueError()
    if abs(sum(s.distance_m for s in steps)-route['distance']) > max(20, route['distance']*.02):
        raise ValueError()
    return points, steps


def parse_route(data, station_id, origin, destination):
    try:
        if data.get('code') != 'Ok':
            if data.get('code') in {'NoRoute', 'NoSegment'}:
                raise HTTPException(422, 'No driving route was found to this station from your location.')
            raise ValueError()
        route = data['routes'][0]
        if route['geometry']['type'] != 'LineString':
            raise ValueError()
        coordinates, steps = navigation_geometry(route)
        waypoints = data['waypoints']
        if len(waypoints) != 2:
            raise ValueError()
        # A provider response must actually connect the requested endpoints.
        first = DirectionsOrigin(latitude=coordinates[0][1], longitude=coordinates[0][0])
        last = DirectionsOrigin(latitude=coordinates[-1][1], longitude=coordinates[-1][0])
        if distance_m(first, origin) > 1100 or distance_m(last, destination) > 1100:
            raise ValueError()
        return DirectionsPreview(station_id=station_id, distance_m=route['distance'],
            duration_s=route['duration'], coordinates=coordinates, steps=steps, origin=origin,
            destination=destination, origin_snap_distance_m=waypoints[0]['distance'],
            destination_snap_distance_m=waypoints[1]['distance'])
    except HTTPException:
        raise
    except (KeyError, TypeError, ValueError, IndexError, AttributeError, ValidationError):
        raise HTTPException(502, 'The routing service returned an unusable route. Please retry later.') from None


async def fetch_route(station_id, origin, destination):
    global _cooldown_until
    base = settings.DIRECTIONS_OSRM_BASE_URL.rstrip('/')
    parsed = urlsplit(base)
    if (parsed.scheme != 'https' or not parsed.hostname or parsed.username or parsed.password
            or parsed.query or parsed.fragment or not parsed.path.endswith('/route/v1/driving')):
        raise HTTPException(503, 'Directions are temporarily unavailable.')
    coordinates = f'{origin.longitude:.6f},{origin.latitude:.6f};{destination.longitude:.6f},{destination.latitude:.6f}'
    params = dict(geometries='geojson', overview='full' if distance_m(origin, destination) < 100000
                  else 'simplified', alternatives='false', steps='true', generate_hints='false',
                  radiuses='1000;1000')
    try:
        async with httpx.AsyncClient(timeout=httpx.Timeout(20, connect=5), follow_redirects=False) as client:
            async with client.stream('GET', base + '/' + coordinates, params=params,
                headers={'User-Agent': 'Octane/0.3.4 (+https://github.com/VipulChoudhary-cmd/octane)',
                         'Accept': 'application/json'}) as response:
                if response.status_code in (429, 503):
                    retry = response.headers.get('retry-after', '')
                    try:
                        seconds = (int(retry) if retry.isdecimal() else math.ceil(
                            (parsedate_to_datetime(retry)-datetime.now(timezone.utc)).total_seconds()))
                    except (TypeError, ValueError, OverflowError):
                        seconds = 60
                    seconds = max(60, seconds)
                    _cooldown_until = time.monotonic() + seconds
                    raise HTTPException(503, 'The free routing service is busy. Please try again later.',
                                        headers={'Retry-After': str(seconds)})
                if response.status_code != 200:
                    raise HTTPException(503, 'Directions could not be calculated. Please retry later.')
                content = bytearray()
                async for block in response.aiter_bytes():
                    content.extend(block)
                    if len(content) > 2 * 1024 * 1024:
                        raise HTTPException(502, 'This route is too detailed to display. Choose a closer station.')
                import json
                return parse_route(json.loads(content), station_id, origin, destination)
    except HTTPException:
        raise
    except (httpx.HTTPError, ValueError):
        raise HTTPException(503, 'Directions could not be loaded. Check your connection and retry.') from None


async def preview_route(db, station_id, origin, destination):
    if distance_m(origin, destination) > 1_200_000:
        raise HTTPException(422, 'The starting point is too far from this station for a route preview.')
    key = (str(station_id), round(origin.latitude, 6), round(origin.longitude, 6),
           destination.latitude, destination.longitude)
    now = time.monotonic()
    cached = _cache.get(key)
    if cached and cached[0] > now:
        _cache.move_to_end(key)
        return cached[1]
    if now < _cooldown_until:
        raise HTTPException(503, 'The free routing service is busy. Please try again later.',
                            headers={'Retry-After': str(math.ceil(_cooldown_until-now))})
    acquired = await db.scalar(text('SELECT pg_try_advisory_xact_lock(:key)'), {'key': GATE_KEY})
    if not acquired:
        raise HTTPException(429, 'Routing is busy. Please retry in a few seconds.', headers={'Retry-After': '2'})
    await asyncio.sleep(1.05)
    route = await fetch_route(station_id, origin, destination)
    _cache[key] = (time.monotonic() + 120, route)
    _cache.move_to_end(key)
    while len(_cache) > 8:
        _cache.popitem(last=False)
    return route
