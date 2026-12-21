"""Small, explicit public projection of mapped station facilities."""
from typing import Literal

from pydantic import BaseModel


class StationFacility(BaseModel):
    code: Literal['wheelchair', 'air_filling', 'toilets', 'accessible_toilets',
                  'drinking_water', 'car_wash', 'convenience_store', 'atm']
    label: str
    details: str | None = None
    source: Literal['OpenStreetMap'] | None = 'OpenStreetMap'
    availability: Literal['MAPPED_AVAILABLE', 'UNKNOWN'] = 'MAPPED_AVAILABLE'
