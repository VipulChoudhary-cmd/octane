"""Explicit public read models; no contributor identity, GPS or storage keys."""
import uuid
from datetime import datetime
from pydantic import BaseModel, Field
from app.schemas.station import NearbyStationResponse
from app.schemas.facility import StationFacility


class StationDetails(NearbyStationResponse):
    facilities: list[StationFacility] = Field(default_factory=list)
    distance_m: float | None = None
    created_at: datetime
    updated_at: datetime
    evaluated_at: datetime
    freshness_policy: dict[str, int]
    report_count: int
    evidence_count: int


class ReportFuel(BaseModel):
    fuel_type_id: uuid.UUID
    fuel_name: str
    availability_status: str
    matches_filter: bool = False


class HistoryReport(BaseModel):
    id: uuid.UUID
    station_id: uuid.UUID
    station_name: str
    reported_at: datetime
    verification_status: str
    items: list[ReportFuel]
    evidence_count: int
    moderation_state: str = "VISIBLE"
    moderation_reason: str | None = None
    publicly_visible: bool = True


class HistoryEvidence(BaseModel):
    id: uuid.UUID
    station_id: uuid.UUID
    station_name: str
    report_id: uuid.UUID
    uploaded_at: datetime
    image_url: str | None
    reported_at: datetime
    verification_status: str
    items: list[ReportFuel]
    moderation_state: str = "VISIBLE"
    moderation_reason: str | None = None
    publicly_visible: bool = True


class HistoryStation(NearbyStationResponse):
    distance_m: float | None = None
    created_at: datetime


class ReportPage(BaseModel):
    items: list[HistoryReport]
    limit: int
    offset: int
    has_more: bool


class EvidencePage(BaseModel):
    items: list[HistoryEvidence]
    limit: int
    offset: int
    has_more: bool


class StationPage(BaseModel):
    items: list[HistoryStation]
    limit: int
    offset: int
    has_more: bool


class ContributionStats(BaseModel):
    reports: int = Field(ge=0)
    stations: int = Field(ge=0)
    evidence: int = Field(ge=0)
