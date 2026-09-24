"""Health and diagnostics endpoints."""

from datetime import datetime, timezone
from fastapi import APIRouter, Depends
from sqlalchemy import text
from sqlalchemy.ext.asyncio import AsyncSession
from app.core.config import settings
from app.db.session import get_db
from app.schemas.health import HealthResponse

router = APIRouter()


@router.get("", response_model=HealthResponse, summary="Check service health and configuration")
async def get_health(
    check_db: bool = False,
    db: AsyncSession = Depends(get_db),
) -> HealthResponse:
    """
    Returns API health status, version, and the active configured spatial thresholds.
    Optionally queries database connection and PostGIS availability if `check_db=true`.
    """
    db_connected = None
    postgis_available = None

    if check_db:
        try:
            result = await db.execute(text("SELECT PostGIS_Version();"))
            version = result.scalar()
            db_connected = True
            postgis_available = version is not None
        except Exception:
            db_connected = False
            postgis_available = False

    return HealthResponse(
        status="healthy",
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
            "anchor_nerul": {
                "latitude": settings.INITIAL_LATITUDE,
                "longitude": settings.INITIAL_LONGITUDE,
            },
        },
    )
