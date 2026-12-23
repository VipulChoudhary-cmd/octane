"""Small public reference-rate cache. Never receives trips, users or GPS.

At most one refresh per 24 h/process (6 h after failure), no API key or retry.
Only numeric facts are retained, with source dates; no source prose/images.
"""
import asyncio
from datetime import date, datetime, timedelta, timezone
from html import unescape
from html.parser import HTMLParser
import io
import json
from pathlib import Path
import re
import time
from urllib.parse import urlsplit
import httpx
from pypdf.errors import PyPdfError
from app.core.config import settings
from app.schemas.energy_prices import PriceBook, ReferenceRate, ChargingPrice

PPAC = 'https://ppac.gov.in/'
MNGL = 'https://www.mngl.in/cng/rate-card'
_book = None
_next_refresh = 0.0
_task = None


def seed_book():
    return PriceBook.model_validate_json((Path(__file__).resolve().parents[1]/'reference_data/energy_prices.json').read_bytes())


def valid_date(value):
    if value < date(2020, 1, 1) or value > datetime.now(timezone.utc).date() + timedelta(days=1):
        raise ValueError('Invalid source date')
    return value


def rate(energy, amount, area, lat, lon, day, source, url):
    if not 40 <= amount <= 250:
        raise ValueError('Unexpected published rate')
    return ReferenceRate(energy=energy, amount=amount, low=round(amount*.95, 2), high=round(amount*1.05, 2),
        area=area, latitude=lat, longitude=lon, reference_date=valid_date(day), source=source,
        source_url=url, basis='published_reference')


class Links(HTMLParser):
    def __init__(self):
        super().__init__(); self.links = []
    def handle_starttag(self, tag, attrs):
        if tag == 'a': self.links.extend(v for k,v in attrs if k == 'href' and v)


def latest_metro_link(html):
    parser = Links(); parser.feed(html)
    candidates = []
    for url in parser.links:
        parsed = urlsplit(url)
        match = re.search(r'DailyPriceMSHSD_Metro_(\d{2}\.\d{2}\.\d{4})\.pdf$', url)
        if (parsed.scheme == 'https' and parsed.netloc == 'ppac.gov.in' and match
                and parsed.path in {'/download.php'} and parsed.query.startswith('file=importantnews/')):
            day = valid_date(datetime.strptime(match[1], '%d.%m.%Y').date())
            candidates.append((day, url))
    if not candidates: raise ValueError('No metro bulletin')
    return max(candidates)[1]


def parse_metro_pdf(raw, url):
    from pypdf import PdfReader
    reader = PdfReader(io.BytesIO(raw), strict=True)
    text = reader.pages[0].extract_text(extraction_mode='layout')[:100000]
    if not all(s in text for s in ['Retail Selling Price of Petrol', 'Retail Selling Price of Diesel', 'Mumbai']):
        raise ValueError('Unexpected metro table')
    # Both side-by-side tables must have matching date and four ordered cities.
    pattern = r'(\d{1,2}-[A-Za-z]{3}-\d{2})\s+' + r'\s+'.join([r'(\d{2,3}\.\d{2})']*4)
    matches = list(re.finditer(pattern, text))
    if not matches or re.findall(r'\b(?:Delhi|Mumbai|Chennai|Kolkata)\b', text[:matches[0].start()]) != ['Delhi','Mumbai','Chennai','Kolkata']*2:
        raise ValueError('Changed metro column order')
    rows = [m.groups() for m in matches]
    if len(rows)<2 or rows[0][0] != rows[1][0]: raise ValueError('Unpaired metro rows')
    day = valid_date(datetime.strptime(rows[0][0], '%d-%b-%y').date())
    if day != datetime.strptime(re.search(r'(\d{2}\.\d{2}\.\d{4})\.pdf$', url)[1], '%d.%m.%Y').date():
        raise ValueError('Bulletin dates differ')
    return [rate(energy, float(row[2]), 'Mumbai (IOC reference)', 19.076, 72.8777,
        day, 'PPAC / IndianOil metro bulletin', url) for energy,row in zip(['PETROL','DIESEL'], rows[:2])]


def parse_mngl(html):
    text = unescape(re.sub('<[^>]+>', ' ', html))
    match = re.search(r'Revision in Prices w\.e\.f\. Midnight of\s+(\d{1,2})(?:st|nd|rd|th)?\s+(\w{3}),\s+(\d{4})', text)
    if not match: raise ValueError('No CNG reference date')
    day = datetime.strptime(' '.join(match.groups()), '%d %b %Y').date()
    areas = {'Pune GA': ('Pune',18.5204,73.8567), 'Nasik GA': ('Nashik',19.9975,73.7898),
        'Nanded GA': ('Nanded',19.1383,77.321), 'Sindudurg GA': ('Sindhudurg',16.0,73.69)}
    result = []
    for row in re.findall(r'<tr\b[^>]*>(.*?)</tr>', html, re.S|re.I):
        cells = [unescape(re.sub('<[^>]+>', ' ', c)).strip() for c in re.findall(r'<td\b[^>]*>(.*?)</td>', row, re.S|re.I)]
        if len(cells)>=2 and cells[0] in areas:
            area,lat,lon=areas[cells[0]]
            result.append(rate('CNG', float(cells[1]), area+' (MNGL reference)', lat,lon,day,'MNGL published rate card',MNGL))
    if len(result)!=4: raise ValueError('Incomplete Maharashtra CNG card')
    return result


async def bounded_get(client, url, limit):
    async with client.stream('GET', url) as response:
        response.raise_for_status()
        data=bytearray()
        async for block in response.aiter_bytes():
            data.extend(block)
            if len(data)>limit: raise ValueError('Price source exceeds bound')
        return bytes(data)


async def refresh():
    global _book, _next_refresh
    current = _book or seed_book()
    rates=list(current.rates); successes=0
    async with httpx.AsyncClient(timeout=httpx.Timeout(18,connect=5), follow_redirects=False,
            headers={'User-Agent':'Octane/0.4.2 (+https://github.com/VipulChoudhary-cmd/octane)'}) as client:
        for provider in ['ppac','mngl']:
            try:
                if provider=='ppac':
                    html=(await bounded_get(client,PPAC,500000)).decode('utf-8')
                    url=latest_metro_link(html)
                    raw=await bounded_get(client,url,5_000_000)
                    fresh=await asyncio.to_thread(parse_metro_pdf,raw,url)
                else:
                    fresh=parse_mngl((await bounded_get(client,MNGL,200000)).decode('utf-8'))
                # Older or changed source layouts cannot overwrite newer facts.
                for item in fresh:
                    previous=[r for r in rates if (r.energy,r.area)==(item.energy,item.area)]
                    if previous and previous[0].reference_date>item.reference_date: continue
                    rates=[r for r in rates if (r.energy,r.area)!=(item.energy,item.area)]+[item]
                successes+=1
            except (httpx.HTTPError, ValueError, KeyError, IndexError, OSError, PyPdfError):
                pass  # No user data or upstream response/query logging.
    _book=PriceBook(rates=rates,checked_at=datetime.now(timezone.utc),
        refresh_status='refreshed' if successes==2 else 'partial' if successes else 'unavailable')
    _next_refresh=time.monotonic()+(86400 if successes==2 else 21600)


async def price_book():
    global _book, _task, _next_refresh
    if _book is None: _book=seed_book()
    if settings.ENERGY_PRICE_REFRESH_ENABLED and time.monotonic()>=_next_refresh and (_task is None or _task.done()):
        _next_refresh=time.monotonic()+21600
        _task=asyncio.create_task(refresh())
    if _task is not None and not _task.done():
        try: await asyncio.wait_for(asyncio.shield(_task), timeout=20)
        except asyncio.TimeoutError: pass
    return _book


def charging_price(charging):
    """Accept only an unambiguous INR/kWh number/range or unconditional Free.

    Conditional/time/session/connector-specific or mixed currencies stay text.
    Existing provider attribution remains available on station details.
    """
    if not charging or not charging.get('pricing'): return None
    value=charging['pricing'].strip()
    if value.casefold()=='free': low=high=0.0
    else:
        match=re.fullmatch(r'(?:₹|INR|Rs\.?)\s*(\d+(?:\.\d{1,2})?)(?:\s*[-–]\s*(\d+(?:\.\d{1,2})?))?\s*(?:/|per)\s*kWh',value,re.I)
        if not match: return None
        low=float(match[1]); high=float(match[2] or match[1])
    if not 0<=low<=high<=200: return None
    day=(charging.get('source_updated_at') or charging.get('snapshot_date') or '')[:10]
    try: day=valid_date(date.fromisoformat(day))
    except ValueError: return None
    attrs=charging.get('attributions') or []
    return ChargingPrice(low=low,high=high,reference_date=day,
        source=(charging.get('source') or 'Published EV directory')[:160],
        source_url=attrs[0]['source_url'] if attrs else 'https://openchargemap.org/')
