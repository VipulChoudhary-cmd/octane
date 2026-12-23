"""Occasional, bounded Photon searches. No query/GPS logging or durable history.

The offline GeoNames subset remains usable without the upstream service.
The public Photon service has no SLA; never retry/rotate providers on failure.
"""
import asyncio
from collections import OrderedDict, deque
from functools import lru_cache
import gzip
import json
import logging
import math
from pathlib import Path
import time
from urllib.parse import urlsplit

import httpx
from sqlalchemy import text
from sqlalchemy.exc import SQLAlchemyError
from app.core.config import settings
from app.schemas.place_search import PlaceSuggestion, PlaceSearchResponse

logging.getLogger('httpx').setLevel(logging.WARNING)
logging.getLogger('httpcore').setLevel(logging.WARNING)
logger = logging.getLogger(__name__)
GATE_KEY = 0x4F435450
_cache = OrderedDict()
_dispatches = deque()
_cooldown_until = 0.0


def normalized(value):
    return ' '.join(value.casefold().split())


@lru_cache(maxsize=1)
def local_index():
    rows = []
    for name in ['maharashtra_places.json.gz', 'maharashtra_osm_places.json.gz']:
        path = Path(__file__).resolve().parents[1]/'reference_data'/name
        with gzip.open(path, 'rt', encoding='utf-8') as f:
            rows.extend(json.load(f)['items'])
    return [(r, normalized(' '.join([r[1], *r[2], r[3], r[6]]))) for r in rows]


def local_suggestions(query):
    q = normalized(query)
    words = q.split()
    matches = [(0 if normalized(r[1]) == q else 1 if normalized(r[1]).startswith(q) else 2,
                -r[7], r) for r, haystack in local_index() if all(w in haystack for w in words)]
    matches.sort(key=lambda v: (v[0], v[1], v[2][1], v[2][0]))
    result = []
    for _, _, r in matches:
        if any(p.name == r[1] and abs(p.latitude-r[4])+abs(p.longitude-r[5]) < .001 for p in result):
            continue
        osm = r[0].startswith('osm:')
        result.append(PlaceSuggestion(id=r[0] if osm else 'gn:'+r[0], name=r[1],
            address=', '.join(s for s in [r[3], 'Maharashtra', 'India'] if s),
            latitude=r[4], longitude=r[5], kind=r[6], source='OpenStreetMap' if osm else 'GeoNames'))
        if len(result) == 8:
            break
    return result


def parse_photon(data, query=''):
    if not isinstance(data, dict) or not isinstance(data.get('features'), list) or len(data['features']) > 100:
        raise ValueError('Invalid search response')
    result = []
    def label(value, limit=160):
        return ' '.join(''.join(c for c in value if c.isprintable()).split())[:limit] if isinstance(value, str) else ''
    for feature in data['features']:
        if not isinstance(feature, dict):
            continue
        p, geometry = feature.get('properties'), feature.get('geometry')
        if not isinstance(p, dict) or not isinstance(geometry, dict) or geometry.get('type') != 'Point':
            continue
        coordinates = geometry.get('coordinates')
        if (not isinstance(coordinates, list) or len(coordinates) != 2
                or any(type(v) not in (int, float) or not math.isfinite(v) for v in coordinates)):
            continue
        lon, lat = coordinates
        if not (15.6 <= lat <= 22.1 and 72.6 <= lon <= 80.95):
            continue
        if label(p.get('countrycode')).upper() != 'IN' or label(p.get('state')).casefold() not in {'maharashtra', 'महाराष्ट्र'}:
            continue
        street = ' '.join(s for s in [label(p.get('housenumber')), label(p.get('street'))] if s)
        name = label(p.get('name'), 180) or street or label(p.get('city'))
        if not name:
            continue
        address = ', '.join(dict.fromkeys(s for s in [street, label(p.get('locality')), label(p.get('city')),
                            label(p.get('county')), 'Maharashtra', label(p.get('postcode')), 'India'] if s and s != name))[:320]
        kind = ('Railway station' if p.get('osm_key') == 'railway' and p.get('osm_value') in {'station', 'halt', 'stop', 'stop_position'} else
                'Bus stop' if p.get('osm_value') in {'bus_stop', 'bus_station'} else
                'Airport' if p.get('osm_key') == 'aeroway' and p.get('osm_value') == 'aerodrome' else
                'Locality' if p.get('osm_value') in {'suburb', 'quarter', 'neighbourhood'} else
                'Address' if street and not p.get('name') else 'Place')
        identity = f"osm:{label(p.get('osm_type'), 2)}:{p.get('osm_id', '')}"
        if len(identity) > 80 or identity == 'osm::':
            continue
        if any(s.id == identity or (s.name == name and s.kind == kind and
                abs(s.latitude-lat)+abs(s.longitude-lon) < .0015) for s in result):
            continue
        result.append(PlaceSuggestion(id=identity, name=name, address=address, latitude=lat,
            longitude=lon, kind=kind, source='OpenStreetMap / Photon'))
        if len(result) == 8:
            break
    if query:
        q = normalized(query)
        result.sort(key=lambda p: (normalized(p.name) != q,
            p.kind != 'Railway station' if 'railway' in q else False))
    return result


async def fetch_photon(query):
    url = settings.PLACE_SEARCH_PHOTON_URL
    parsed = urlsplit(url)
    if (parsed.scheme != 'https' or not parsed.hostname or parsed.username or parsed.password
            or parsed.query or parsed.fragment or parsed.path.rstrip('/') != '/api'):
        raise ValueError('Invalid provider configuration')
    async with httpx.AsyncClient(timeout=httpx.Timeout(8, connect=3), follow_redirects=False) as client:
        async with client.stream('GET', url, params=dict(q=query, limit=16, lang='en', countrycode='IN',
                bbox='72.60,15.60,80.95,22.10'), headers={
                    'User-Agent':'Octane/0.4.1 (+https://github.com/VipulChoudhary-cmd/octane)',
                    'Accept':'application/json'}) as response:
            if response.status_code in {429, 503}:
                raise RuntimeError('busy')
            response.raise_for_status()
            content = bytearray()
            async for block in response.aiter_bytes():
                content.extend(block)
                if len(content) > 524288:
                    raise ValueError('Response exceeds bound')
            return parse_photon(json.loads(content), query)


async def search_places(db, query):
    global _cooldown_until
    local = local_suggestions(query)
    now = time.monotonic()
    key = normalized(query)
    cached = _cache.get(key)
    if cached and cached[0] > now:
        _cache.move_to_end(key)
        return PlaceSearchResponse(items=cached[1], status='cached')
    fallback = lambda status, retry=0: PlaceSearchResponse(items=local, status=status, retry_after_seconds=retry)
    if not settings.PLACE_SEARCH_ENABLED:
        return fallback('local')
    if now < _cooldown_until:
        return fallback('busy', min(3600, max(1, math.ceil(_cooldown_until-now))))
    while _dispatches and _dispatches[0] < now-86400:
        _dispatches.popleft()
    if len(_dispatches) >= 120 or sum(t > now-3600 for t in _dispatches) >= 30:
        return fallback('limited', 3600)
    try:
        acquired = await db.scalar(text('SELECT pg_try_advisory_xact_lock(:key)'), {'key': GATE_KEY})
    except SQLAlchemyError as error:
        logger.warning('Place search gate unavailable (%s)', type(error).__name__)
        return fallback('unavailable', 15)
    if not acquired:
        return fallback('busy', 3)
    # Coordinate dispatch across overlapping deploys, not only within one worker.
    await asyncio.sleep(1.1)
    _dispatches.append(time.monotonic())
    try:
        online = await fetch_photon(query)
        combined = list(online)
        for place in local:
            if not any(normalized(p.name) == normalized(place.name) and
                    abs(p.latitude-place.latitude)+abs(p.longitude-place.longitude) < .003 for p in combined):
                combined.append(place)
        combined = combined[:8]
        _cache[key] = (time.monotonic()+3600, combined)
        _cache.move_to_end(key)
        while len(_cache) > 128:
            _cache.popitem(last=False)
        return PlaceSearchResponse(items=combined, status='ok')
    except (httpx.HTTPError, ValueError, RuntimeError) as error:
        status = error.response.status_code if isinstance(error, httpx.HTTPStatusError) else None
        logger.warning('Place search upstream unavailable (%s, status=%s)', type(error).__name__, status)
        busy = isinstance(error, RuntimeError)
        _cooldown_until = time.monotonic() + (60 if busy else 15)
        return fallback('busy' if busy else 'unavailable', 60 if busy else 15)
