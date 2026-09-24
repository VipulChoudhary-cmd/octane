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
