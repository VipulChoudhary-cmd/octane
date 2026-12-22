import uuid
from datetime import datetime
from typing import Literal
from pydantic import BaseModel, ConfigDict, Field

CrowdLevel = Literal['LOW', 'MODERATE', 'BUSY']


class CrowdCreate(BaseModel):
    model_config = ConfigDict(extra='forbid')
    level: CrowdLevel
    submission_id: uuid.UUID
    latitude: float = Field(ge=-90, le=90, allow_inf_nan=False)
    longitude: float = Field(ge=-180, le=180, allow_inf_nan=False)
    gps_accuracy_meters: float = Field(gt=0, le=35, allow_inf_nan=False)


class CrowdStatus(BaseModel):
    station_id: uuid.UUID
    level: CrowdLevel | None = None
    reported_at: datetime | None = None
    expires_at: datetime | None = None
    report_count: int = 0
    evaluated_at: datetime
    ttl_seconds: int = 3600


class CrowdCreated(BaseModel):
    station_id: uuid.UUID
    level: CrowdLevel
    reported_at: datetime
    expires_at: datetime
