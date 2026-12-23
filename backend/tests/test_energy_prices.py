import asyncio
from datetime import date
from pathlib import Path
import pytest
from app.services import energy_prices as prices
from app.services.external_ev import metadata
from .test_station_contributions import station_api


@pytest.fixture(autouse=True)
def reset(monkeypatch):
    monkeypatch.setattr(prices,'_book',None)
    monkeypatch.setattr(prices,'_task',None)
    monkeypatch.setattr(prices,'_next_refresh',0)
    monkeypatch.setattr(prices.settings,'ENERGY_PRICE_REFRESH_ENABLED',False)


def test_seed_is_identical_on_mobile_and_has_dated_facts_and_explicit_assumptions():
    book=prices.seed_book()
    assert {r.energy for r in book.rates}=={'PETROL','DIESEL','CNG','LPG','ELECTRIC'}
    assert len([r for r in book.rates if r.basis=='published_reference'])==6
    assert all(r.low<=r.amount<=r.high and r.source_url.startswith('https://') for r in book.rates)


def test_pdf_discovery_uses_only_fixed_ppac_host_and_expected_document_path():
    url='https://ppac.gov.in/download.php?file=importantnews/123_PP_9_a_DailyPriceMSHSD_Metro_22.12.2026.pdf'
    assert prices.latest_metro_link('<a href="'+url+'">Prices</a>')==url
    for bad in [url.replace('ppac.gov.in','evil.test'),url.replace('/download.php','/private'),url.replace('2026.pdf','2099.pdf')]:
        with pytest.raises(ValueError):prices.latest_metro_link('<a href="'+bad+'">Prices</a>')


def test_pdf_parser_checks_city_columns_and_pairs_dates(monkeypatch):
    import pypdf
    text='Retail Selling Price of Petrol Retail Selling Price of Diesel Delhi Mumbai Chennai Kolkata Delhi Mumbai Chennai Kolkata\n22-Dec-26 102.12 111.21 107.77 113.51 22-Dec-26 95.20 97.83 99.55 99.82'
    class Page:
        def extract_text(self,**kwargs):return text
    class Reader:
        pages=[Page()]
        def __init__(self,*a,**kw):pass
    monkeypatch.setattr(pypdf,'PdfReader',Reader)
    url='https://ppac.gov.in/download.php?file=importantnews/test_DailyPriceMSHSD_Metro_22.12.2026.pdf'
    rows=prices.parse_metro_pdf(b'fixture',url)
    assert [(r.energy,r.amount) for r in rows]==[('PETROL',111.21),('DIESEL',97.83)]
    correct=text
    text=text.replace('Delhi Mumbai Chennai Kolkata','Delhi Chennai Mumbai Kolkata')
    with pytest.raises(ValueError):prices.parse_metro_pdf(b'fixture',url)
    text=correct
    text=text.replace('22-Dec-26 95.20','21-Dec-26 95.20')
    with pytest.raises(ValueError):prices.parse_metro_pdf(b'fixture',url)


def test_mngl_parser_keeps_only_selected_maharashtra_areas():
    text='Revision in Prices w.e.f. Midnight of <b>12th Nov, 2026</b>'
    text+=''.join(f'<tr><td>{area}</td><td>{amount}</td></tr>' for area,amount in
        [('Pune GA',99),('Nasik GA',99.75),('Nanded GA',97.25),('Sindudurg GA',94),('Valasad GA',87)])
    rows=prices.parse_mngl(text)
    assert len(rows)==4 and all(r.reference_date==date(2026,11,12) for r in rows)
    assert {r.amount for r in rows}=={99,99.75,97.25,94}
    with pytest.raises(ValueError):prices.parse_mngl(text.replace('99.75','999.75'))


@pytest.mark.parametrize('text',['Paid','18','USD 18/kWh','₹20/min','₹18/kWh + GST','Free for hotel guests','AC ₹14/kWh DC ₹24/kWh','₹NaN/kWh','₹25-14/kWh'])
def test_ambiguous_charging_prices_are_never_treated_as_a_unit_tariff(text):
    assert prices.charging_price(dict(pricing=text,snapshot_date='2026-12-20')) is None


def test_charging_tariffs_preserve_range_free_and_original_source_date():
    for text,expected in [('₹18/kWh',(18,18)),('₹17.9-25.99/kWh',(17.9,25.99)),('Free',(0,0))]:
        row=prices.charging_price(dict(pricing=text,snapshot_date='2026-12-20',source_updated_at='2024-03-01T00:00:00Z',source='Test directory'))
        assert (row.low,row.high)==expected and row.reference_date==date(2024,3,1)
    actual=[prices.charging_price(v) for v in metadata().values()]
    assert len([v for v in actual if v is not None])>100


async def test_source_outage_preserves_dated_fallback_and_does_not_retry_on_each_request(monkeypatch):
    calls=[]
    async def fail(*args):calls.append(args[1]);raise ValueError('Invalid source')
    monkeypatch.setattr(prices,'bounded_get',fail)
    monkeypatch.setattr(prices.settings,'ENERGY_PRICE_REFRESH_ENABLED',True)
    first,second=await asyncio.gather(prices.price_book(),prices.price_book())
    assert first.refresh_status==second.refresh_status=='unavailable'
    await prices.price_book()
    assert len(calls)==2 and first.rates==prices.seed_book().rates


async def test_public_price_endpoint_requires_no_location_account_or_key(station_api):
    response=await station_api[0].get('/api/v1/energy/prices')
    assert response.status_code==200 and response.headers['cache-control']=='public, max-age=3600'
    assert len(response.json()['rates'])==11
