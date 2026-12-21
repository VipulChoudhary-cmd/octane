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
from app.schemas.directions import DirectionsOrigin, DirectionsPreview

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


def parse_route(data, station_id, origin, destination):
    try:
        if data.get('code') != 'Ok':
            if data.get('code') in {'NoRoute', 'NoSegment'}:
                raise HTTPException(422, 'No driving route was found to this station from your location.')
            raise ValueError()
        route = data['routes'][0]
        if route['geometry']['type'] != 'LineString':
            raise ValueError()
        coordinates = route['geometry']['coordinates']
        if not isinstance(coordinates, list) or not 2 <= len(coordinates) <= 20000:
            raise ValueError()
        for pair in coordinates:
            if not isinstance(pair, list) or len(pair) != 2:
                raise ValueError()
            lon, lat = pair
            if (type(lon) not in (int, float) or type(lat) not in (int, float)
                    or not math.isfinite(lon) or not math.isfinite(lat)
                    or not -180 <= lon <= 180 or not -90 <= lat <= 90):
                raise ValueError()
        waypoints = data['waypoints']
        if len(waypoints) != 2:
            raise ValueError()
        # A provider response must actually connect the requested endpoints.
        first = DirectionsOrigin(latitude=coordinates[0][1], longitude=coordinates[0][0])
        last = DirectionsOrigin(latitude=coordinates[-1][1], longitude=coordinates[-1][0])
        if distance_m(first, origin) > 1100 or distance_m(last, destination) > 1100:
            raise ValueError()
        return DirectionsPreview(station_id=station_id, distance_m=route['distance'],
            duration_s=route['duration'], coordinates=coordinates, origin=origin,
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
                  else 'simplified', alternatives='false', steps='false', generate_hints='false',
                  radiuses='1000;1000')
    try:
        async with httpx.AsyncClient(timeout=httpx.Timeout(20, connect=5), follow_redirects=False) as client:
            async with client.stream('GET', base + '/' + coordinates, params=params,
                headers={'User-Agent': 'Octane/0.3.3 (+https://github.com/VipulChoudhary-cmd/octane)',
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
