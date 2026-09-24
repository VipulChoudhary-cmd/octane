from datetime import datetime
from typing import List, Optional
import uuid
from pydantic import BaseModel, Field
from app.core.constants import AvailabilityStatus, StationVerificationStatus

class UserLocation(BaseModel):
    latitude: float = Field(..., ge=-90, le=90)
    longitude: float = Field(..., ge=-180, le=180)

class StationFuelAvailability(BaseModel):
    id: uuid.UUID
    name: str
    category: str
    availability_status: AvailabilityStatus
    freshness: Optional[str] = None
    reported_at: Optional[datetime] = None

class NearbyStationResponse(BaseModel):
    id: uuid.UUID
    name: str
    brand: str
    latitude: float
    longitude: float
    distance_m: float
    verification_status: StationVerificationStatus
    fuel_types: List[StationFuelAvailability]

class NearbyStationsResponse(BaseModel):
    user_location: UserLocation
    radius_m: float
    stations: List[NearbyStationResponse]
