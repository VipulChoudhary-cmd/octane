from datetime import date, datetime
from typing import Literal
from pydantic import BaseModel, Field, model_validator


class ReferenceRate(BaseModel):
    energy: Literal['PETROL', 'DIESEL', 'CNG', 'LPG', 'ELECTRIC']
    amount: float = Field(gt=0, le=500, allow_inf_nan=False)
    low: float = Field(gt=0, le=500, allow_inf_nan=False)
    high: float = Field(gt=0, le=500, allow_inf_nan=False)
    area: str = Field(min_length=1, max_length=100)
    latitude: float = Field(ge=15.6, le=22.1)
    longitude: float = Field(ge=72.6, le=80.95)
    reference_date: date
    source: str = Field(min_length=1, max_length=160)
    source_url: str = Field(max_length=500)
    basis: Literal['published_reference', 'assumption']

    @model_validator(mode='after')
    def ordered(self):
        if not self.low <= self.amount <= self.high:
            raise ValueError('Invalid rate range')
        return self


class PriceBook(BaseModel):
    version: Literal[1] = 1
    rates: list[ReferenceRate] = Field(min_length=5, max_length=20)
    checked_at: datetime | None = None
    refresh_status: Literal['bundled', 'refreshed', 'partial', 'unavailable'] = 'bundled'


class ChargingPrice(BaseModel):
    low: float = Field(ge=0, le=200, allow_inf_nan=False)
    high: float = Field(ge=0, le=200, allow_inf_nan=False)
    reference_date: date
    source: str = Field(max_length=160)
    source_url: str = Field(max_length=500)
