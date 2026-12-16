"""Schemas for user-submitted availability reports."""

import uuid
from datetime import datetime

from pydantic import BaseModel, Field

from app.core.constants import AvailabilityStatus, VerificationStatus


class AvailabilityReportCreate(BaseModel):
    station_id: uuid.UUID
    fuel_type_id: uuid.UUID
    availability_status: AvailabilityStatus
    latitude: float = Field(..., ge=-90, le=90)
    longitude: float = Field(..., ge=-180, le=180)
    gps_accuracy_meters: float = Field(default=0, ge=0)


class AvailabilityReportCurrentState(BaseModel):
    availability_status: AvailabilityStatus
    freshness: str
    reported_at: datetime


class AvailabilityReportResponse(BaseModel):
    id: uuid.UUID
    station_id: uuid.UUID
    fuel_type_id: uuid.UUID
    fuel_type_name: str
    availability_status: AvailabilityStatus
    verification_result: VerificationStatus
    distance_from_station_meters: float
    created_at: datetime
    current_availability: AvailabilityReportCurrentState


class FuelEntry(BaseModel):
    fuel_type_id: uuid.UUID
    availability_status: AvailabilityStatus


class Visit(BaseModel):
    station_id: uuid.UUID
    latitude: float = Field(ge=-90, le=90)
    longitude: float = Field(ge=-180, le=180)
    gps_accuracy_meters: float = Field(ge=0, allow_inf_nan=False)


class Batch(Visit):
    items: list[FuelEntry] = Field(min_length=2, max_length=9)


class BatchResult(BaseModel):
    station_id: uuid.UUID
    reports: list[AvailabilityReportResponse]


class Confirm(Visit):
    fuel_type_id: uuid.UUID
    report_id: uuid.UUID


class ConfirmResult(BaseModel):
    report_id: uuid.UUID
    created_at: datetime
