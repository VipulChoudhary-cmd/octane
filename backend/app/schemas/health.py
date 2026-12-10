"""Pydantic schemas for service health checks."""

from datetime import datetime
from typing import Dict, Any, Optional
from pydantic import BaseModel, Field


class HealthResponse(BaseModel):
    status: str = Field(default="healthy", description="healthy/degraded readiness, or alive when DB unchecked")
    service: str = Field(default="octane-backend", description="Service identifier")
    version: str = Field(default="0.1.0", description="Semantic service version")
    environment: str = Field(..., description="Current execution environment")
    timestamp: datetime = Field(..., description="Current UTC timestamp of response")
    database_connected: Optional[bool] = Field(default=None, description="Database connection health check")
    postgis_available: Optional[bool] = Field(default=None, description="PostGIS extension status")
    spatial_thresholds: Dict[str, Any] = Field(
        ..., description="Configured geographic thresholds in meters and GPS accuracy"
    )
