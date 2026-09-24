"""Station discovery endpoints."""

import uuid
from collections import defaultdict

from fastapi import APIRouter, Depends, Query
from geoalchemy2 import Geography, Geometry
from geoalchemy2.functions import ST_DWithin, ST_Distance, ST_MakePoint, ST_SetSRID, ST_X, ST_Y
from sqlalchemy import cast, select
from sqlalchemy.ext.asyncio import AsyncSession

from app.api.deps import get_db
from app.core.config import settings
from app.core.constants import AvailabilityStatus
from app.models.fuel_station import FuelStation
from app.models.fuel_type import FuelType
from app.models.station_current_availability import StationCurrentAvailabilityView
from app.models.station_fuel_type import StationFuelType
from app.schemas.station import (
    NearbyStationResponse,
    NearbyStationsResponse,
    StationFuelAvailability,
    UserLocation,
)

router = APIRouter()


@router.get("/nearby", response_model=NearbyStationsResponse, summary="Find nearby fuel stations")
async def get_nearby_stations(
    latitude: float = Query(..., ge=-90, le=90, description="User latitude"),
    longitude: float = Query(..., ge=-180, le=180, description="User longitude"),
    radius_m: float = Query(
        default=settings.DEFAULT_SEARCH_RADIUS_M,
        gt=0,
        le=settings.MAX_SEARCH_RADIUS_M,
        description="Search radius in meters",
    ),
    fuel_type_id: uuid.UUID | None = Query(default=None, description="Filter by fuel type"),
    availability_status: AvailabilityStatus | None = Query(
        default=None, description="Filter by availability status"
    ),
    db: AsyncSession = Depends(get_db),
) -> NearbyStationsResponse:
    """Return stations within ``radius_m``, nearest first, with their fuel status."""
    # Geography input keeps both distance functions in meters. The station column is
    # left unwrapped in ST_DWithin so PostGIS can use its geography GiST index.
    user_geography = cast(
        ST_SetSRID(ST_MakePoint(longitude, latitude), 4326),
        Geography(geometry_type="POINT", srid=4326),
    )

    station_stmt = (
        select(
            FuelStation.id,
            FuelStation.name,
            FuelStation.operator.label("brand"),
            FuelStation.verification_status,
            ST_Y(cast(FuelStation.location, Geometry(srid=4326))).label("latitude"),
            ST_X(cast(FuelStation.location, Geometry(srid=4326))).label("longitude"),
            ST_Distance(FuelStation.location, user_geography).label("distance_m"),
        )
        .where(ST_DWithin(FuelStation.location, user_geography, radius_m))
        .order_by("distance_m")
    )
    result = await db.execute(station_stmt)
    station_rows = result.all()
    station_ids = [row.id for row in station_rows]
    fuels_by_station: dict[uuid.UUID, list[StationFuelAvailability]] = defaultdict(list)

    if station_ids:
        fuels_stmt = (
            select(
                StationFuelType.station_id,
                FuelType.id.label("fuel_type_id"),
                FuelType.name.label("fuel_name"),
                FuelType.category,
                StationCurrentAvailabilityView.fuel_status,
                StationCurrentAvailabilityView.freshness,
                StationCurrentAvailabilityView.reported_at,
            )
            .select_from(StationFuelType)
            .join(FuelType, StationFuelType.fuel_type_id == FuelType.id)
            .outerjoin(
                StationCurrentAvailabilityView,
                (StationFuelType.station_id == StationCurrentAvailabilityView.station_id)
                & (StationFuelType.fuel_type_id == StationCurrentAvailabilityView.fuel_type_id),
            )
            .where(
                StationFuelType.station_id.in_(station_ids),
                StationFuelType.is_available_product.is_(True),
            )
            .order_by(FuelType.display_order, FuelType.name)
        )
        fuel_rows = (await db.execute(fuels_stmt)).all()
        for fuel in fuel_rows:
            fuels_by_station[fuel.station_id].append(
                StationFuelAvailability(
                    id=fuel.fuel_type_id,
                    name=fuel.fuel_name,
                    category=fuel.category,
                    availability_status=(
                        AvailabilityStatus(fuel.fuel_status)
                        if fuel.fuel_status
                        else AvailabilityStatus.UNKNOWN
                    ),
                    freshness=fuel.freshness,
                    reported_at=fuel.reported_at,
                )
            )

    stations = []
    for row in station_rows:
        station_fuels = fuels_by_station[row.id]
        if fuel_type_id and not any(fuel.id == fuel_type_id for fuel in station_fuels):
            continue
        if availability_status and not any(
            fuel.availability_status == availability_status for fuel in station_fuels
        ):
            continue
        stations.append(
            NearbyStationResponse(
                id=row.id,
                name=row.name,
                brand=row.brand,
                latitude=row.latitude,
                longitude=row.longitude,
                distance_m=row.distance_m,
                verification_status=row.verification_status,
                fuel_types=station_fuels,
            )
        )

    return NearbyStationsResponse(
        user_location=UserLocation(latitude=latitude, longitude=longitude),
        radius_m=radius_m,
        stations=stations,
    )
