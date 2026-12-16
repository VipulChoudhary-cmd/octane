"""Availability report submission endpoints."""

import uuid
from datetime import datetime, timedelta, timezone

from fastapi import APIRouter, Depends, Header, HTTPException, status
from geoalchemy2 import Geography
from geoalchemy2.elements import WKTElement
from geoalchemy2.functions import ST_DWithin, ST_Distance, ST_MakePoint, ST_SetSRID
from sqlalchemy import cast, select, func, String
from app.models.reliability import Confirmation, ModerationAudit
from app.schemas.report import Batch, BatchResult, Confirm, ConfirmResult
from app.services.contribution_history import require_station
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
    response = await _create(request, user, db)
    record_receipt(db, user.id, "REPORT", idempotency_key, request, response)
    await db.commit()
    return response


async def _verify(request, db):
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

    return report_point, raw_distance, verification


async def _lock_fuel(db, station_id, fuel_id):
    await transaction_lock(db, "current", str(station_id), str(fuel_id))


async def _create(request, user, db):
    await _lock_fuel(db, request.station_id, request.fuel_type_id)
    await transaction_lock(db, "report", str(user.id), str(request.station_id), str(request.fuel_type_id))
    station = await db.get(FuelStation, request.station_id, with_for_update={"read": True})
    if station is None or getattr(station,"active",True) is False:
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

    report_point, raw_distance, verification = await _verify(request, db)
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
    return response


@router.post("/batch", status_code=201)
async def batch(request: Batch, user: User = Depends(get_current_user),
                db: AsyncSession = Depends(get_db),
                key: uuid.UUID = Header(alias="Idempotency-Key")) -> BatchResult:
    previous = await replay(db, user.id, "BATCH", key, request)
    if previous is not None:
        return BatchResult.model_validate(previous)
    ids = [item.fuel_type_id for item in request.items]
    if len(set(ids)) != len(ids):
        raise HTTPException(422, "Select each fuel only once")
    reports = {}
    for item in sorted(request.items, key=lambda entry: entry.fuel_type_id):
        single = AvailabilityReportCreate(**request.model_dump(exclude={"items"}), **item.model_dump())
        try:
            reports[item.fuel_type_id] = await _create(single, user, db)
        except HTTPException as error:
            raise HTTPException(error.status_code, {"fuel_type_id": str(item.fuel_type_id),
                                                   "message": error.detail}) from error
    result = BatchResult(station_id=request.station_id, reports=[reports[f] for f in ids])
    record_receipt(db, user.id, "BATCH", key, request, result)
    await db.commit()
    return result


@router.get("/confirmations/{station_id}")
async def eligible(station_id: uuid.UUID, user: User = Depends(get_current_user),
                   db: AsyncSession = Depends(get_db)):
    await require_station(db, station_id)
    current = StationCurrentAvailabilityView
    count = select(func.count()).select_from(Confirmation).where(
        Confirmation.report_id == current.report_id,
        Confirmation.fuel_type_id == current.fuel_type_id)
    extra = []
    if user.role == "ADMIN":
        own = select(ModerationAudit.id).where(
            ModerationAudit.action == "ADMIN_CONFIRM",
            ModerationAudit.administrator_id == user.id,
            ModerationAudit.target_id == current.report_id,
            ModerationAudit.new_state["fuel_type_id"].astext == cast(current.fuel_type_id, String))
        extra.append(own.exists().label("admin_confirmed"))
    rows = await db.execute(select(current.fuel_type_id, current.report_id, current.fuel_status,
        current.reported_at, count.scalar_subquery().label("total"),
        ((AvailabilityReport.user_id != user.id) &
         (count.where(Confirmation.user_id == user.id).scalar_subquery() == 0)).label("eligible"), *extra)
        .join(AvailabilityReport, AvailabilityReport.id == current.report_id)
        .join(StationFuelType, (StationFuelType.station_id == current.station_id) &
              (StationFuelType.fuel_type_id == current.fuel_type_id))
        .join(FuelType, FuelType.id == current.fuel_type_id)
        .where(current.station_id == station_id, StationFuelType.is_available_product,
               FuelType.is_active, current.fuel_status.in_(["AVAILABLE", "UNAVAILABLE", "LIMITED"]),
               current.report_verification.in_(["VERIFIED", "POSSIBLE", "ADMIN"])))
    from fastapi.encoders import jsonable_encoder
    from fastapi.responses import JSONResponse
    return JSONResponse(jsonable_encoder([dict(row) for row in rows.mappings()]),
                        headers={"Cache-Control": "private, no-store"})


@router.post("/confirmations", status_code=201)
async def confirm(request: Confirm, user: User = Depends(get_current_user),
                  db: AsyncSession = Depends(get_db),
                  key: uuid.UUID = Header(alias="Idempotency-Key")) -> ConfirmResult:
    previous = await replay(db, user.id, "CONFIRM", key, request)
    if previous is not None:
        return ConfirmResult.model_validate(previous)
    await _lock_fuel(db, request.station_id, request.fuel_type_id)
    await require_station(db, request.station_id)
    report = await db.get(AvailabilityReport, request.report_id, with_for_update=True)
    if not report or report.station_id != request.station_id or report.moderation_state != "VISIBLE":
        raise HTTPException(404, "Report unavailable")
    if report.user_id == user.id:
        raise HTTPException(403, "You cannot confirm your own report")
    offered = await db.get(StationFuelType, (request.station_id, request.fuel_type_id), with_for_update=True)
    fuel = await db.get(FuelType, request.fuel_type_id)
    if not offered or not offered.is_available_product or not fuel or not fuel.is_active:
        raise HTTPException(422, "Fuel unavailable")
    current = await db.get(StationCurrentAvailabilityView, (request.station_id, request.fuel_type_id))
    if (not current or current.report_id != request.report_id or
            current.report_verification not in ("VERIFIED", "POSSIBLE", "ADMIN") or
            current.fuel_status not in ("AVAILABLE", "UNAVAILABLE", "LIMITED")):
        raise HTTPException(409, "Report changed. Refresh the station.")
    if await db.get(Confirmation, (request.report_id, user.id, request.fuel_type_id)):
        raise HTTPException(409, "Already confirmed")
    _, distance, verification = await _verify(request, db)
    row = Confirmation(report_id=report.id, user_id=user.id, fuel_type_id=request.fuel_type_id,
                       station_id=request.station_id, accuracy=request.gps_accuracy_meters,
                       distance=distance, verification=verification.value)
    db.add(row)
    await db.flush()
    result = ConfirmResult(report_id=report.id, created_at=row.created_at)
    record_receipt(db, user.id, "CONFIRM", key, request, result)
    await db.commit()
    return result
