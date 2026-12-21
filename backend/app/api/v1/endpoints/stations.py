"""Station discovery endpoints."""

import uuid
from typing import Literal

from fastapi import APIRouter, Depends, Header, HTTPException, Query
from geoalchemy2.elements import WKTElement
from geoalchemy2 import Geography, Geometry
from geoalchemy2.functions import ST_DWithin, ST_Distance, ST_MakePoint, ST_SetSRID, ST_X, ST_Y
from sqlalchemy import and_, cast, func, or_, select
from sqlalchemy.ext.asyncio import AsyncSession

from app.api.deps import get_current_user, get_db
from app.core.config import settings
from app.core.constants import AvailabilityStatus
from app.models.fuel_station import FuelStation
from app.models.fuel_type import FuelType
from app.models.station_current_availability import StationCurrentAvailabilityView
from app.models.station_fuel_type import StationFuelType
from app.models.user import User
from app.services.station_contributions import check_scope, duplicate_candidates, point
from app.services.contribution_history import station_fuels as load_station_fuels
from app.services.station_discovery import eligible_availability_join, freshness_expression, utc_now
from app.schemas.station import (
    NearbyStationResponse,
    NearbyStationsResponse,
    StationFuelAvailability,
    UserLocation,
    DuplicateStationsResponse,
    StationCreate,
    StationCreated,
)
from app.services.ev_charging import ev_sql, charging_metadata
from app.services.external_ev import public_directory_sql
from app.models import OsmStationSource
from sqlalchemy import text

router = APIRouter()


@router.get("/map", summary="Bounded map window with server clusters and separate coverage/area counts")
async def get_map_stations(
    south: float = Query(..., ge=-85, le=85, allow_inf_nan=False),
    west: float = Query(..., ge=-180, le=180, allow_inf_nan=False),
    north: float = Query(..., ge=-85, le=85, allow_inf_nan=False),
    east: float = Query(..., ge=-180, le=180, allow_inf_nan=False),
    zoom: float = Query(default=12, ge=0, le=24, allow_inf_nan=False),
    fuel_type_ids: list[uuid.UUID] | None = Query(default=None, max_length=100),
    hide_unavailable: bool = Query(default=False),
    ev_only: bool = Query(default=False),
    db: AsyncSession = Depends(get_db),
):
    from app.services.map_discovery import map_stations
    return await map_stations(db, south=south,west=west,north=north,east=east,zoom=zoom,
        fuel_ids=fuel_type_ids or (),hide_unavailable=hide_unavailable, ev_only=ev_only)


@router.get("/nearby", response_model=NearbyStationsResponse, summary="Find nearby fuel stations")
async def get_nearby_stations(
    latitude: float = Query(..., ge=-90, le=90, allow_inf_nan=False, description="User latitude"),
    longitude: float = Query(..., ge=-180, le=180, allow_inf_nan=False, description="User longitude"),
    radius_m: float = Query(
        default=settings.DEFAULT_SEARCH_RADIUS_M,
        gt=0,
        le=settings.MAX_SEARCH_RADIUS_M,
        allow_inf_nan=False,
        description="Search radius in meters",
    ),
    fuel_type_id: uuid.UUID | None = Query(default=None, description="Filter by fuel type"),
    fuel_type_ids: list[uuid.UUID] | None = Query(default=None, max_length=100, description="Repeated IDs; match any selected fuel"),
    q: str = Query(default="", max_length=200),
    availability_status: Literal["AVAILABLE", "UNAVAILABLE", "LIMITED", "UNKNOWN", "STALE"] | None = Query(
        default=None, description="Filter by availability status"
    ),
    verification: Literal["ALL", "VERIFIED", "UNVERIFIED"] = Query(default="ALL"),
    sort: Literal["distance"] = Query(default="distance"),
    limit: int = Query(default=100, ge=1, le=200),
    ev_only: bool = Query(default=False),
    db: AsyncSession = Depends(get_db),
) -> NearbyStationsResponse:
    """Public Navi Mumbai discovery. Fuel selections use ANY; state must match that fuel.

    AVAILABLE/UNAVAILABLE/LIMITED require a FRESH report. UNKNOWN includes no
    eligible report. STALE preserves the last state older than the legacy 6h window.
    Distances are straight-line metres. The legacy single fuel parameter is retained.
    """
    now = utc_now()
    selected_fuels = set(fuel_type_ids or [])
    if fuel_type_id:
        selected_fuels.add(fuel_type_id)
    if selected_fuels:
        valid_ids = set((await db.scalars(select(FuelType.id).where(
            FuelType.id.in_(selected_fuels), FuelType.is_active.is_(True),
        ))).all())
        if valid_ids != selected_fuels:
            raise HTTPException(422, "Select only supported, active fuel type identifiers")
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
            FuelStation.address,
            FuelStation.city.label("locality"),
            FuelStation.verification_status,
            FuelStation.is_verified,
            FuelStation.source,
            select(func.jsonb_agg(OsmStationSource.tags)).where(
                OsmStationSource.station_id==FuelStation.id).scalar_subquery().label('charging_tags'),
            ST_Y(cast(FuelStation.location, Geometry(srid=4326))).label("latitude"),
            ST_X(cast(FuelStation.location, Geometry(srid=4326))).label("longitude"),
            ST_Distance(FuelStation.location, user_geography).label("distance_m"),
        )
        .where(FuelStation.active.is_(True), ST_DWithin(FuelStation.location, user_geography, radius_m), text(public_directory_sql('fuel_stations')))
        .where(
            ST_Y(cast(FuelStation.location, Geometry(srid=4326))).between(settings.STATION_SCOPE_SOUTH, settings.STATION_SCOPE_NORTH),
            ST_X(cast(FuelStation.location, Geometry(srid=4326))).between(settings.STATION_SCOPE_WEST, settings.STATION_SCOPE_EAST),
        )
        .order_by("distance_m", FuelStation.id)
    )
    query = q.strip()
    if ev_only:
        station_stmt = station_stmt.where(text(ev_sql('fuel_stations')))
    if query:
        # Escape SQL LIKE metacharacters so user input is literal partial text.
        pattern = "%" + query.replace("\\", "\\\\").replace("%", "\\%").replace("_", "\\_") + "%"
        station_stmt = station_stmt.where(or_(*[
            field.ilike(pattern, escape="\\")
            for field in (FuelStation.name, FuelStation.operator, FuelStation.address, FuelStation.city)
        ]))
    verified = and_(FuelStation.is_verified.is_(True), FuelStation.verification_status.in_(["VERIFIED", "OFFICIAL"]))
    if verification != "ALL":
        station_stmt = station_stmt.where(verified if verification == "VERIFIED" else ~verified)
    if selected_fuels or availability_status:
        freshness = freshness_expression(StationCurrentAvailabilityView.reported_at, now)
        matching = select(StationFuelType.station_id).outerjoin(
            StationCurrentAvailabilityView,
            eligible_availability_join(StationFuelType, StationCurrentAvailabilityView),
        ).where(
            StationFuelType.station_id == FuelStation.id,
            StationFuelType.is_available_product.is_(True),
        )
        if selected_fuels:
            matching = matching.where(StationFuelType.fuel_type_id.in_(selected_fuels))
        if availability_status == "UNKNOWN":
            matching = matching.where(func.coalesce(StationCurrentAvailabilityView.fuel_status, "UNKNOWN") == "UNKNOWN")
        elif availability_status == "STALE":
            matching = matching.where(freshness == "STALE")
        elif availability_status:
            matching = matching.where(
                StationCurrentAvailabilityView.fuel_status == availability_status,
                freshness == "FRESH",
            )
        station_stmt = station_stmt.where(matching.exists())
    # Apply all filters in SQL before the bounded limit, without N+1 reads.
    station_stmt = station_stmt.limit(limit + 1)
    result = await db.execute(station_stmt)
    all_rows = result.all()
    has_more = len(all_rows) > limit
    station_rows = all_rows[:limit]
    station_ids = [row.id for row in station_rows]
    fuels_by_station = await load_station_fuels(db, station_ids, now)

    stations = []
    for row in station_rows:
        station_fuels = fuels_by_station[row.id]
        stations.append(
            NearbyStationResponse(
                id=row.id,
                name=row.name,
                brand=row.brand,
                address=row.address,
                locality=row.locality,
                latitude=row.latitude,
                longitude=row.longitude,
                distance_m=row.distance_m,
                verification_status=row.verification_status,
                is_verified=row.is_verified,
                source=row.source,
                fuel_types=station_fuels,
                **charging_metadata([dict(tags=t) for t in row.charging_tags or []],
                    any(f.category=='ELECTRIC' for f in station_fuels),row.id),
            )
        )

    return NearbyStationsResponse(
        user_location=UserLocation(latitude=latitude, longitude=longitude),
        radius_m=radius_m,
        stations=stations,
        limit=limit,
        has_more=has_more,
        evaluated_at=now,
        freshness_policy={"fresh_minutes": settings.FRESHNESS_FRESH_MINUTES,
                          "recent_hours": settings.FRESHNESS_RECENT_HOURS,
                          "stale_hours": settings.FRESHNESS_STALE_HOURS},
        max_radius_m=settings.MAX_SEARCH_RADIUS_M,
        default_radius_m=settings.DEFAULT_SEARCH_RADIUS_M,
    )


@router.get("/duplicates", response_model=DuplicateStationsResponse)
async def check_duplicates(
    latitude: float = Query(ge=-90, le=90, allow_inf_nan=False),
    longitude: float = Query(ge=-180, le=180, allow_inf_nan=False),
    name: str = Query(min_length=2, max_length=255),
    brand: str = Query(min_length=1, max_length=128),
    db: AsyncSession = Depends(get_db),
) -> DuplicateStationsResponse:
    check_scope(latitude, longitude)
    return DuplicateStationsResponse(candidates=await duplicate_candidates(db, latitude, longitude, name, brand))


@router.post("", response_model=StationCreated, status_code=201)
async def create_station(
    request: StationCreate,
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
    idempotency_key: uuid.UUID | None = Header(None, alias="Idempotency-Key"),
) -> StationCreated:
    from app.services.contribution_reliability import replay, record_receipt, station_write_lock
    previous = await replay(db, user.id, "STATION", idempotency_key, request)
    if previous is not None:
        return StationCreated.model_validate(previous)
    await station_write_lock(db)
    check_scope(request.latitude, request.longitude)
    if request.gps_accuracy_meters > settings.STATION_MAX_GPS_ACCURACY_M:
        raise HTTPException(422, f"GPS accuracy must be {settings.STATION_MAX_GPS_ACCURACY_M:g} m or better")
    raw_distance = await db.scalar(select(ST_Distance(
        point(request.latitude, request.longitude),
        point(request.reporter_latitude, request.reporter_longitude),
    )))
    if settings.calculate_effective_distance(raw_distance, request.gps_accuracy_meters) > settings.STATION_MAX_EFFECTIVE_DISTANCE_M:
        raise HTTPException(422, "Selected station location is too far from your current GPS location")
    fuels = (await db.scalars(select(FuelType).where(
        FuelType.id.in_(request.fuel_type_ids), FuelType.is_active.is_(True),
    ).order_by(FuelType.display_order, FuelType.name))).all()
    if len(fuels) != len(request.fuel_type_ids):
        raise HTTPException(422, "Select only supported, active fuel type identifiers")
    candidates = await duplicate_candidates(db, request.latitude, request.longitude, request.name, request.brand)
    confirmed = set(request.confirmed_distinct_station_ids)
    if any(c.blocks_creation or c.id not in confirmed for c in candidates):
        raise HTTPException(409, detail={
            "code": "STATION_DUPLICATE_REVIEW",
            "message": ("This matches an existing station and cannot be added again."
                        if any(c.blocks_creation for c in candidates)
                        else "Review nearby stations and explicitly confirm this is a distinct station."),
            "candidates": [c.model_dump(mode="json") for c in candidates],
        })
    station = FuelStation(
        name=request.name, operator=request.brand, address=request.address,
        location=WKTElement(f"POINT({request.longitude} {request.latitude})", srid=4326),
        created_by=user.id, source="COMMUNITY", is_verified=False,
        verification_status="COMMUNITY_ADDED",
    )
    station.offered_fuels = [StationFuelType(fuel_type_id=f.id) for f in fuels]
    try:
        db.add(station)
        await db.flush()
        response = StationCreated(
            id=station.id, name=station.name, brand=station.operator, address=station.address,
            latitude=request.latitude, longitude=request.longitude, distance_m=raw_distance,
            verification_status=station.verification_status, is_verified=False, source=station.source,
            created_by=user.id, created_at=station.created_at, updated_at=station.updated_at,
            fuel_types=[StationFuelAvailability(id=f.id, name=f.name, category=f.category,
                availability_status=AvailabilityStatus.UNKNOWN) for f in fuels],
        )
        record_receipt(db, user.id, "STATION", idempotency_key, request, response)
        await db.commit()
        return response
    except Exception:
        await db.rollback()
        raise
