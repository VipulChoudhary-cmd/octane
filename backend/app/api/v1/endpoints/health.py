"""Health and diagnostics endpoints."""

import asyncio
from datetime import datetime, timezone
from fastapi import APIRouter, Depends, Response
from sqlalchemy import text
from sqlalchemy.ext.asyncio import AsyncSession
from app.core.config import settings
from app.core.constants import NERUL_LATITUDE, NERUL_LONGITUDE
from app.core.geography import NAVI_MUMBAI_LATITUDE, NAVI_MUMBAI_LONGITUDE
from app.db.session import get_db
from app.schemas.health import HealthResponse

router = APIRouter()


@router.get("", response_model=HealthResponse, summary="Check service health and configuration")
async def get_health(
    response: Response,
    check_db: bool = True,
    db: AsyncSession = Depends(get_db),
) -> HealthResponse:
    """
    Returns API health status, version, and the active configured spatial thresholds.
    Readiness includes PostgreSQL and PostGIS by default. An explicit
    `check_db=false` is only a liveness check and never claims readiness.
    """
    db_connected = None
    postgis_available = None

    if check_db:
        try:
            await asyncio.wait_for(db.execute(text("SELECT 1")), timeout=5)
            db_connected = True
        except Exception:
            db_connected = False
        try:
            if not db_connected:
                raise ConnectionError("Database unavailable")
            result = await asyncio.wait_for(db.execute(text("SELECT PostGIS_Version();")), timeout=5)
            version = result.scalar()
            postgis_available = version is not None
        except Exception:
            postgis_available = False

    ready = db_connected is True and postgis_available is True
    if check_db and not ready:
        response.status_code = 503

    return HealthResponse(
        status=("healthy" if ready else "degraded") if check_db else "alive",
        service="octane-backend",
        version="0.1.0",
        environment=settings.ENVIRONMENT,
        timestamp=datetime.now(timezone.utc),
        database_connected=db_connected,
        postgis_available=postgis_available,
        spatial_thresholds={
            "verified_distance_m": settings.VERIFIED_DISTANCE_M,
            "possible_distance_m": settings.POSSIBLE_DISTANCE_M,
            "duplicate_warning_distance_m": settings.DUPLICATE_WARNING_DISTANCE_M,
            "default_search_radius_m": settings.DEFAULT_SEARCH_RADIUS_M,
            "max_acceptable_gps_accuracy_m": settings.MAX_ACCEPTABLE_GPS_ACCURACY_M,
            "anchor_maharashtra": {
                "latitude": settings.INITIAL_LATITUDE,
                "longitude": settings.INITIAL_LONGITUDE,
            },
            "anchor_navi_mumbai": {
                "latitude": NAVI_MUMBAI_LATITUDE,
                "longitude": NAVI_MUMBAI_LONGITUDE,
            },
            # Preserve the historical diagnostic key for existing clients.
            "anchor_nerul": {
                "latitude": NERUL_LATITUDE,
                "longitude": NERUL_LONGITUDE,
            },
        },
    )
