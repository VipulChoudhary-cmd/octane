"""Availability report submission endpoints."""

import uuid
from datetime import datetime, timedelta, timezone

from fastapi import APIRouter, Depends, HTTPException, status
from geoalchemy2 import Geography
from geoalchemy2.elements import WKTElement
from geoalchemy2.functions import ST_DWithin, ST_Distance, ST_MakePoint, ST_SetSRID
from sqlalchemy import cast, select, text
from sqlalchemy.dialects.postgresql import insert as pg_insert
from sqlalchemy.ext.asyncio import AsyncSession

from app.api.deps import get_db
from app.core.config import settings
from app.core.constants import VerificationStatus
from app.models.availability_report import AvailabilityReport
from app.models.availability_report_item import AvailabilityReportItem
from app.models.fuel_station import FuelStation
from app.models.fuel_type import FuelType
from app.models.station_current_availability import StationCurrentAvailabilityView
from app.models.station_fuel_type import StationFuelType
from app.models.user import User
from app.schemas.report import AvailabilityReportCreate, AvailabilityReportResponse

router = APIRouter()

# Until authentication exists, all submissions use one clearly identified reporter row.
# This development-only identity satisfies the existing non-null users foreign key.
DEV_REPORTER_ID = uuid.UUID("00000000-0000-0000-0000-000000000099")
DEV_REPORTER_EMAIL = "development-reporter@octane.invalid"


async def _development_reporter(db: AsyncSession) -> User:
    """Get or create the stable anonymous/development reporter required by the schema."""
    user = await db.get(User, DEV_REPORTER_ID)
    if user is not None:
        return user

    # The schema's users table references auth.users. The standalone project schema
    # provides this small auth table; this row is not an authenticated user/session.
    await db.execute(
        text("""INSERT INTO auth.users (id, email) VALUES (:id, :email)
            ON CONFLICT (id) DO NOTHING"""),
        {"id": DEV_REPORTER_ID, "email": DEV_REPORTER_EMAIL},
    )
    await db.execute(
        pg_insert(User)
        .values(
            id=DEV_REPORTER_ID,
            email=DEV_REPORTER_EMAIL,
            name="Development Reporter",
        )
        .on_conflict_do_nothing(),
    )
    user = await db.get(User, DEV_REPORTER_ID)
    assert user is not None
    return user


@router.post(
    "/availability",
    response_model=AvailabilityReportResponse,
    status_code=status.HTTP_201_CREATED,
    summary="Submit fuel availability at a station",
)
async def create_availability_report(
    request: AvailabilityReportCreate,
    db: AsyncSession = Depends(get_db),
) -> AvailabilityReportResponse:
    station = await db.get(FuelStation, request.station_id)
    if station is None:
        raise HTTPException(status_code=404, detail="Station not found")

    fuel = await db.get(FuelType, request.fuel_type_id)
    if fuel is None or not fuel.is_active:
        raise HTTPException(status_code=404, detail="Fuel type not found")

    offered = await db.scalar(
        select(StationFuelType.station_id).where(
            StationFuelType.station_id == request.station_id,
            StationFuelType.fuel_type_id == request.fuel_type_id,
            StationFuelType.is_available_product.is_(True),
        )
    )
    if offered is None:
        raise HTTPException(status_code=422, detail="Fuel type is not offered at this station")

    if request.gps_accuracy_meters > settings.MAX_ACCEPTABLE_GPS_ACCURACY_M:
        raise HTTPException(
            status_code=422,
            detail=f"GPS accuracy must be {settings.MAX_ACCEPTABLE_GPS_ACCURACY_M:g} m or better",
        )

    report_point = cast(
        ST_SetSRID(ST_MakePoint(request.longitude, request.latitude), 4326),
        Geography(geometry_type="POINT", srid=4326),
    )
    raw_distance = await db.scalar(select(ST_Distance(FuelStation.location, report_point)).where(
        FuelStation.id == request.station_id
    ))
    verification = settings.evaluate_verification_status(raw_distance, request.gps_accuracy_meters)
    if verification == VerificationStatus.MISMATCH:
        raise HTTPException(status_code=422, detail="Your location is too far from this station to submit a report")

    user = await _development_reporter(db)
    now = datetime.now(timezone.utc)
    duplicate_cutoff = now - timedelta(minutes=settings.DUPLICATE_REPORT_WINDOW_MINUTES)
    nearby_duplicate = await db.scalar(
        select(AvailabilityReport.id)
        .join(AvailabilityReportItem, AvailabilityReportItem.report_id == AvailabilityReport.id)
        .where(
            AvailabilityReport.station_id == request.station_id,
            AvailabilityReport.user_id == user.id,
            AvailabilityReport.reported_at >= duplicate_cutoff,
            AvailabilityReportItem.fuel_type_id == request.fuel_type_id,
            AvailabilityReportItem.status == request.availability_status.value,
            ST_DWithin(
                AvailabilityReport.report_location,
                report_point,
                settings.DUPLICATE_WARNING_DISTANCE_M,
            ),
        )
        .limit(1)
    )
    if nearby_duplicate is not None:
        raise HTTPException(
            status_code=409,
            detail="A matching report was submitted for this station recently",
        )

    report = AvailabilityReport(
        station_id=request.station_id,
        user_id=user.id,
        report_location=WKTElement(f"POINT({request.longitude} {request.latitude})", srid=4326),
        gps_accuracy_meters=request.gps_accuracy_meters,
        verification_status=verification.value,
        verification_distance_meters=raw_distance,
    )
    report.items.append(
        AvailabilityReportItem(
            fuel_type_id=request.fuel_type_id,
            status=request.availability_status.value,
        )
    )
    db.add(report)
    await db.commit()
    await db.refresh(report)

    current = await db.get(
        StationCurrentAvailabilityView,
        (request.station_id, request.fuel_type_id),
    )
    if current is None:
        # The view is derived from the item just committed; this indicates a schema error.
        raise HTTPException(status_code=500, detail="Current availability could not be refreshed")

    return AvailabilityReportResponse(
        id=report.id,
        station_id=request.station_id,
        fuel_type_id=request.fuel_type_id,
        fuel_type_name=fuel.name,
        availability_status=request.availability_status,
        verification_result=verification,
        distance_from_station_meters=raw_distance,
        created_at=report.created_at,
        current_availability={
            "availability_status": current.fuel_status,
            "freshness": current.freshness,
            "reported_at": current.reported_at,
        },
    )
