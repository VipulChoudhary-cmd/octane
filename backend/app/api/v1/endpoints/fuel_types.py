"""Public, database-driven active fuel catalog and station contribution policy."""

from fastapi import APIRouter, Depends
from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession

from app.api.deps import get_db
from app.core.config import settings
from app.models.fuel_type import FuelType
from app.schemas.fuel_type import FuelCatalogResponse, FuelTypeResponse, StationCreationPolicy

router = APIRouter()


@router.get("", response_model=FuelCatalogResponse)
async def get_fuel_types(db: AsyncSession = Depends(get_db)) -> FuelCatalogResponse:
    fuels = (await db.scalars(select(FuelType).where(FuelType.is_active.is_(True)).order_by(
        FuelType.display_order, FuelType.name, FuelType.id
    ))).all()
    return FuelCatalogResponse(
        discovery_policy={"default_radius_m": settings.DEFAULT_SEARCH_RADIUS_M,
                          "max_radius_m": settings.MAX_SEARCH_RADIUS_M,
                          "fresh_minutes": settings.FRESHNESS_FRESH_MINUTES,
                          "recent_hours": settings.FRESHNESS_RECENT_HOURS,
                          "stale_hours": settings.FRESHNESS_STALE_HOURS},
        fuel_types=[FuelTypeResponse(
            id=f.id, code=f.code, name=f.name, category=f.category,
            description=f.description, metadata=f.metadata_ or {}, display_order=f.display_order,
        ) for f in fuels],
        station_creation_policy=StationCreationPolicy(
            max_gps_accuracy_m=settings.STATION_MAX_GPS_ACCURACY_M,
            max_effective_distance_m=settings.STATION_MAX_EFFECTIVE_DISTANCE_M,
            duplicate_strong_m=settings.STATION_DUPLICATE_STRONG_M,
            duplicate_review_m=settings.STATION_DUPLICATE_REVIEW_M,
            scope_south=settings.STATION_SCOPE_SOUTH, scope_north=settings.STATION_SCOPE_NORTH,
            scope_west=settings.STATION_SCOPE_WEST, scope_east=settings.STATION_SCOPE_EAST,
        ),
    )
