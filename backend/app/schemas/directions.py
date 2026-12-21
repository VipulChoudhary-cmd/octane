"""Private, ephemeral driving route preview; no trip history is persisted."""
import uuid
from pydantic import BaseModel, ConfigDict, Field


class DirectionsOrigin(BaseModel):
    model_config = ConfigDict(extra='forbid')
    latitude: float = Field(ge=-90, le=90, allow_inf_nan=False)
    longitude: float = Field(ge=-180, le=180, allow_inf_nan=False)


class DirectionsPreview(BaseModel):
    station_id: uuid.UUID
    distance_m: float = Field(ge=0, le=3_000_000, allow_inf_nan=False)
    duration_s: float = Field(ge=0, le=172800, allow_inf_nan=False)
    coordinates: list[tuple[float, float]] = Field(min_length=2, max_length=20000)
    origin: DirectionsOrigin
    destination: DirectionsOrigin
    origin_snap_distance_m: float = Field(ge=0, le=1000, allow_inf_nan=False)
    destination_snap_distance_m: float = Field(ge=0, le=1000, allow_inf_nan=False)
    profile: str = 'driving'
    provider: str = 'FOSSGIS / OSRM'
    attribution: str = '© OpenStreetMap contributors'
    live_traffic: bool = False
