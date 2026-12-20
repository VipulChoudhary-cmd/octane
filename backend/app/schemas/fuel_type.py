import uuid
from typing import Any

from pydantic import BaseModel


class FuelTypeResponse(BaseModel):
    id: uuid.UUID
    code: str
    name: str
    category: str
    description: str | None
    metadata: dict[str, Any]
    display_order: int


class StationCreationPolicy(BaseModel):
    max_gps_accuracy_m: float
    max_effective_distance_m: float
    duplicate_strong_m: float
    duplicate_review_m: float
    scope_south: float
    scope_north: float
    scope_west: float
    scope_east: float
    scope_description: str = "Configurable Maharashtra service envelope; not an authoritative administrative boundary"


class FuelCatalogResponse(BaseModel):
    fuel_types: list[FuelTypeResponse]
    station_creation_policy: StationCreationPolicy
    discovery_policy: dict[str, float]
