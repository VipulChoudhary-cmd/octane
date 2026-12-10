"""Availability report submission endpoints."""

import uuid
from datetime import datetime, timedelta, timezone

from fastapi import APIRouter, Depends, Header, HTTPException, status
from geoalchemy2 import Geography
from geoalchemy2.elements import WKTElement
from geoalchemy2.functions import ST_DWithin, ST_Distance, ST_MakePoint, ST_SetSRID
from sqlalchemy import cast, select
from sqlalchemy.ext.asyncio import AsyncSession

from app.api.deps import get_current_user, get_db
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
from app.services.contribution_reliability import replay, record_receipt, transaction_lock

router = APIRouter()

@router.post(
    "/availability",
    response_model=AvailabilityReportResponse,
    status_code=status.HTTP_201_CREATED,
    summary="Submit fuel availability at a station",
)
async def create_availability_report(
    request: AvailabilityReportCreate,
    user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db),
    idempotency_key: uuid.UUID | None = Header(None, alias="Idempotency-Key"),
) -> AvailabilityReportResponse:
    previous = await replay(db, user.id, "REPORT", idempotency_key, request)
    if previous is not None:
        return AvailabilityReportResponse.model_validate(previous)
    await transaction_lock(db, "report", str(user.id), str(request.station_id), str(request.fuel_type_id))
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
        ).with_for_update(read=True)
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
    await db.flush()
    await db.refresh(report)

    current = await db.get(
        StationCurrentAvailabilityView,
        (request.station_id, request.fuel_type_id),
    )
    if current is None:
        # The view is derived from the item just committed; this indicates a schema error.
        raise HTTPException(status_code=500, detail="Current availability could not be refreshed")

    response = AvailabilityReportResponse(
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
    record_receipt(db, user.id, "REPORT", idempotency_key, request, response)
    await db.commit()
    return response
