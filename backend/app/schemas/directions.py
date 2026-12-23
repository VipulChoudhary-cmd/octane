"""Private, ephemeral driving route preview; no trip history is persisted."""
import uuid
from datetime import datetime
from pydantic import BaseModel, ConfigDict, Field
from app.schemas.energy_prices import ChargingPrice


class DirectionsOrigin(BaseModel):
    model_config = ConfigDict(extra='forbid')
    latitude: float = Field(ge=-90, le=90, allow_inf_nan=False)
    longitude: float = Field(ge=-180, le=180, allow_inf_nan=False)


class TripDirectionsRequest(BaseModel):
    model_config = ConfigDict(extra='forbid')
    trip_id: uuid.UUID
    origin: DirectionsOrigin
    destination: DirectionsOrigin


class NavigationStep(BaseModel):
    instruction: str = Field(min_length=1, max_length=320)
    maneuver_type: str = Field(max_length=40)
    modifier: str = Field(max_length=30)
    point_index: int = Field(ge=0, lt=20000)
    distance_m: float = Field(ge=0, le=3_000_000, allow_inf_nan=False)
    duration_s: float = Field(ge=0, le=172800, allow_inf_nan=False)


class TripStation(BaseModel):
    id: uuid.UUID
    name: str = Field(max_length=255)
    brand: str = Field(max_length=128)
    address: str = Field(max_length=240)
    latitude: float = Field(ge=-90, le=90, allow_inf_nan=False)
    longitude: float = Field(ge=-180, le=180, allow_inf_nan=False)
    is_fuel: bool
    is_ev: bool
    source: str = Field(max_length=32)
    route_fraction: float = Field(ge=0, le=1, allow_inf_nan=False)
    offset_m: float = Field(ge=0, le=1000.1, allow_inf_nan=False)
    fuel_categories: list[str] = Field(default_factory=list, max_length=5)
    connector_codes: list[str] = Field(default_factory=list, max_length=40)
    charging_price: ChargingPrice | None = None


class RouteStations(BaseModel):
    available: bool
    evaluated_at: datetime
    corridor_m: int = 1000
    items: list[TripStation] = Field(default_factory=list, max_length=2000)
    total_count: int = Field(default=0, ge=0)
    truncated: bool = False


class DirectionsPreview(BaseModel):
    station_id: uuid.UUID
    distance_m: float = Field(ge=0, le=3_000_000, allow_inf_nan=False)
    duration_s: float = Field(ge=0, le=172800, allow_inf_nan=False)
    coordinates: list[tuple[float, float]] = Field(min_length=2, max_length=20000)
    origin: DirectionsOrigin
    destination: DirectionsOrigin
    steps: list[NavigationStep] = Field(default_factory=list, max_length=2000)
    origin_snap_distance_m: float = Field(ge=0, le=1000, allow_inf_nan=False)
    destination_snap_distance_m: float = Field(ge=0, le=1000, allow_inf_nan=False)
    profile: str = 'driving'
    provider: str = 'FOSSGIS / OSRM'
    attribution: str = '© OpenStreetMap contributors'
    live_traffic: bool = False
    route_stations: RouteStations | None = None
