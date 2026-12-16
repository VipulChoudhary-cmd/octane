"""Admin-only review and authenticated, private fuel suggestions."""
import uuid
from datetime import datetime, timezone
from typing import Literal
from fastapi import APIRouter, Depends, HTTPException, Query, Response
from sqlalchemy import select, func, case, cast, or_, String
from geoalchemy2 import Geometry
from sqlalchemy.ext.asyncio import AsyncSession
from app.api.deps import get_administrator, get_current_user, get_db
from app.api.v1.endpoints.history import no_store
from app.api.v1.endpoints.images import get_image_storage
from app.core.config import settings
from app.models import AvailabilityReport, FuelStation, FuelType, Image, StationFuelType, User
from app.models.osm_station_source import OsmStationSource
from app.models.reliability import FuelSuggestion, ModerationAudit
from app.schemas.moderation import ActionResult, AdminPage, FuelAddition, FuelChange, FuelSuggestionCreate, ModerationReason
from app.services.contribution_history import report_items, require_station
from app.services.moderation import audit, change_fuel, locked_station, visibility_change
from starlette.concurrency import run_in_threadpool

router = APIRouter()
admin = APIRouter(prefix="/admin", dependencies=[Depends(get_administrator)])


def page(items, limit, offset):
    return dict(items=items[:limit], limit=limit, offset=offset, has_more=len(items) > limit)


def suggestion_data(s):
    return dict(id=s.id, station_id=s.station_id, fuel_type_id=s.fuel_type_id, state=s.state,
                created_at=s.created_at, decided_at=s.decided_at, reason=s.reason)


@router.post("/stations/{station_id}/fuel-suggestions", response_model=ActionResult, status_code=201)
async def suggest(station_id: uuid.UUID, request: FuelSuggestionCreate, response: Response,
    user: User = Depends(get_current_user), db: AsyncSession = Depends(get_db)):
    no_store(response)
    await require_station(db, station_id)
    await locked_station(db, station_id, write_catalog=True)
    fuel = await db.get(FuelType, request.fuel_type_id)
    if fuel is None or not fuel.is_active:
        raise HTTPException(422, "Select an active catalog fuel")
    offering = await db.get(StationFuelType, (station_id, request.fuel_type_id))
    if offering and offering.is_available_product:
        raise HTTPException(409, "This fuel is already an established offering")
    pending = await db.scalar(select(FuelSuggestion).where(FuelSuggestion.station_id == station_id,
        FuelSuggestion.fuel_type_id == request.fuel_type_id, FuelSuggestion.state == "PENDING"))
    if pending:
        if pending.user_id != user.id:
            raise HTTPException(409, "This fuel already has a pending suggestion")
        return dict(id=pending.id, state=pending.state)
    suggestion = FuelSuggestion(user_id=user.id, station_id=station_id, fuel_type_id=request.fuel_type_id)
    db.add(suggestion)
    await db.flush()
    result = dict(id=suggestion.id, state=suggestion.state)
    await db.commit()
    return result


@router.get("/stations/{station_id}/fuel-suggestions/me", response_model=AdminPage)
async def own_suggestions(station_id: uuid.UUID, response: Response,
    limit: int = Query(20, ge=1, le=100), offset: int = Query(0, ge=0, le=100000),
    user: User = Depends(get_current_user), db: AsyncSession = Depends(get_db)):
    no_store(response)
    rows = (await db.scalars(select(FuelSuggestion).where(FuelSuggestion.station_id == station_id,
        FuelSuggestion.user_id == user.id).order_by(FuelSuggestion.created_at.desc(), FuelSuggestion.id.desc())
        .limit(limit + 1).offset(offset))).all()
    return page([suggestion_data(s) for s in rows], limit, offset)


@admin.get("/stations", response_model=AdminPage)
async def stations(response: Response, verified: bool | None = None, q: str = Query("", max_length=100),
    limit: int = Query(20, ge=1, le=100), offset: int = Query(0, ge=0, le=100000), db: AsyncSession = Depends(get_db)):
    no_store(response)
    query = select(FuelStation, func.ST_Y(cast(FuelStation.location, Geometry)),
                   func.ST_X(cast(FuelStation.location, Geometry)))
    if q.strip():
        query = query.where(or_(*(column.icontains(q.strip(), autoescape=True) for column in
                                 (FuelStation.name, FuelStation.operator, FuelStation.address, FuelStation.city))))
    if verified is not None:
        query = query.where(FuelStation.is_verified == verified)
    rows = (await db.execute(query.order_by(FuelStation.created_at.desc(), FuelStation.id.desc()).limit(limit + 1).offset(offset))).all()
    ids = [s.id for s, _, _ in rows]
    sources = (await db.scalars(select(OsmStationSource).where(OsmStationSource.station_id.in_(ids)))).all() if ids else []
    return page([dict(id=s.id, name=s.name, brand=s.operator, address=s.address,
        active=s.active, latitude=lat, longitude=lng, city=s.city, state=s.state, country=s.country, postal_code=s.postal_code,
        source=s.source, created_by=s.created_by, created_at=s.created_at,
        is_verified=s.is_verified, verification_status=s.verification_status,
        provenance=[dict(element_type=o.element_type, element_id=o.element_id, version=o.version,
            modified_at=o.modified_at, tags=o.tags) for o in sources if o.station_id == s.id]) for s, lat, lng in rows], limit, offset)


@admin.post("/stations/{station_id}/verification/{action}", response_model=ActionResult)
async def station_verification(station_id: uuid.UUID, action: Literal["verify", "unverify"], request: ModerationReason,
    administrator: User = Depends(get_administrator), db: AsyncSession = Depends(get_db)):
    station = await locked_station(db, station_id)
    previous = dict(is_verified=station.is_verified, verification_status=station.verification_status)
    station.is_verified = action == "verify"
    station.verification_status = "VERIFIED" if station.is_verified else "COMMUNITY_ADDED"
    audit(db, administrator, action.upper(), "STATION", station.id, previous,
        dict(is_verified=station.is_verified, verification_status=station.verification_status), request.reason)
    await db.commit()
    return dict(id=station.id, state=station.verification_status)


@admin.get("/stations/{station_id}/fuels", response_model=AdminPage)
async def fuels(station_id: uuid.UUID, response: Response, db: AsyncSession = Depends(get_db)):
    no_store(response)
    if await db.get(FuelStation, station_id) is None:
        raise HTTPException(404, "Station not found")
    rows = (await db.execute(select(StationFuelType, FuelType).join(FuelType)
        .where(StationFuelType.station_id == station_id).order_by(FuelType.display_order, FuelType.id).limit(100))).all()
    return page([dict(id=f.id, name=f.name, active=o.is_available_product, catalog_active=f.is_active) for o, f in rows], 100, 0)


@admin.post("/stations/{station_id}/fuels", response_model=ActionResult)
async def add_fuel(station_id: uuid.UUID, request: FuelAddition,
    administrator: User = Depends(get_administrator), db: AsyncSession = Depends(get_db)):
    await locked_station(db, station_id, write_catalog=True)
    if await db.get(StationFuelType, (station_id, request.fuel_type_id)) is not None:
        raise HTTPException(409, "Fuel association exists; use activate or disable")
    await change_fuel(db, station_id, request.fuel_type_id, True, administrator, request.reason)
    await db.commit()
    return dict(id=request.fuel_type_id, state="ACTIVE")


@admin.patch("/stations/{station_id}/fuels/{fuel_id}", response_model=ActionResult)
async def update_fuel(station_id: uuid.UUID, fuel_id: uuid.UUID, request: FuelChange,
    administrator: User = Depends(get_administrator), db: AsyncSession = Depends(get_db)):
    await locked_station(db, station_id, write_catalog=True)
    if await db.get(StationFuelType, (station_id, fuel_id)) is None:
        raise HTTPException(404, "Fuel offering not found")
    await change_fuel(db, station_id, fuel_id, request.active, administrator, request.reason)
    await db.commit()
    return dict(id=fuel_id, state="ACTIVE" if request.active else "DISABLED")


@admin.get("/fuel-suggestions", response_model=AdminPage)
async def suggestions(response: Response, state: Literal["PENDING", "APPROVED", "REJECTED"] | None = "PENDING",
    limit: int = Query(20, ge=1, le=100), offset: int = Query(0, ge=0, le=100000), db: AsyncSession = Depends(get_db)):
    no_store(response)
    query = select(FuelSuggestion, FuelStation.name, FuelType.name).join(FuelStation).join(FuelType)
    if state:
        query = query.where(FuelSuggestion.state == state)
    rows = (await db.execute(query.order_by(FuelSuggestion.created_at.desc(), FuelSuggestion.id.desc()).limit(limit + 1).offset(offset))).all()
    return page([suggestion_data(s) | dict(station_name=name, fuel_name=fuel, contributor_id=s.user_id) for s, name, fuel in rows], limit, offset)


@admin.post("/fuel-suggestions/{suggestion_id}/{action}", response_model=ActionResult)
async def decide_suggestion(suggestion_id: uuid.UUID, action: Literal["approve", "reject"], request: ModerationReason,
    administrator: User = Depends(get_administrator), db: AsyncSession = Depends(get_db)):
    # Station -> suggestion -> offering is the same order for every decision.
    station_id = await db.scalar(select(FuelSuggestion.station_id).where(FuelSuggestion.id == suggestion_id))
    if station_id is None:
        raise HTTPException(404, "Suggestion not found")
    await locked_station(db, station_id, write_catalog=True)
    suggestion = await db.scalar(select(FuelSuggestion).where(FuelSuggestion.id == suggestion_id).with_for_update())
    if suggestion.state != "PENDING":
        raise HTTPException(409, "This suggestion has already been reviewed")
    if action == "approve":
        await change_fuel(db, station_id, suggestion.fuel_type_id, True, administrator, request.reason)
    suggestion.state = "APPROVED" if action == "approve" else "REJECTED"
    suggestion.decided_by = administrator.id
    suggestion.decided_at = datetime.now(timezone.utc)
    suggestion.reason = request.reason
    audit(db, administrator, action.upper(), "FUEL_SUGGESTION", suggestion.id,
        {"state": "PENDING"}, {"state": suggestion.state}, request.reason)
    await db.commit()
    return dict(id=suggestion.id, state=suggestion.state)


@admin.get("/reports", response_model=AdminPage)
async def reports(response: Response, q: str = Query("", max_length=100), station_id: uuid.UUID | None = None,
    limit: int = Query(20, ge=1, le=100), offset: int = Query(0, ge=0, le=100000), db: AsyncSession = Depends(get_db)):
    no_store(response)
    query = select(AvailabilityReport, FuelStation.name).join(FuelStation)
    if q.strip():
        query = query.where(or_(*(column.icontains(q.strip(), autoescape=True) for column in
            (FuelStation.name, AvailabilityReport.verification_status, AvailabilityReport.moderation_state, cast(AvailabilityReport.id, String)))))
    if station_id:
        query = query.where(AvailabilityReport.station_id == station_id)
    rows = (await db.execute(query.order_by(AvailabilityReport.reported_at.desc(), AvailabilityReport.id.desc()).limit(limit + 1).offset(offset))).all()
    items = await report_items(db, [r.id for r, _ in rows])
    photos = (await db.execute(select(Image.report_id, Image.id).where(Image.deletion_requested_at.is_(None), Image.report_id.in_([r.id for r, _ in rows]))
        .order_by(Image.uploaded_at, Image.id))).all() if rows else []
    return page([dict(id=r.id, station_id=r.station_id, station_name=name, contributor_id=r.user_id,
        reported_at=r.reported_at, verification_status=r.verification_status,
        distance_m=r.verification_distance_meters, accuracy_m=r.gps_accuracy_meters,
        moderation_state=r.moderation_state, moderation_reason=r.moderation_reason,
        evidence_ids=[photo_id for parent, photo_id in photos if parent == r.id],
        items=[i.model_dump(mode="json") for i in items[r.id]]) for r, name in rows], limit, offset)


@admin.post("/reports/{report_id}/{action}", response_model=ActionResult)
async def moderate_report(report_id: uuid.UUID, action: Literal["hide", "restore"], request: ModerationReason,
    administrator: User = Depends(get_administrator), db: AsyncSession = Depends(get_db)):
    report = await db.scalar(select(AvailabilityReport).where(AvailabilityReport.id == report_id).with_for_update())
    if report is None:
        raise HTTPException(404, "Report not found")
    visibility_change(db, report, administrator, action == "restore", request.reason, "REPORT")
    await db.commit()
    return dict(id=report.id, state=report.moderation_state)


@admin.get("/evidence", response_model=AdminPage)
async def evidence(response: Response, station_id: uuid.UUID | None = None,
    state: Literal["ACTIVE","HIDDEN","PENDING"] | None = None,
    sort: Literal["latest","oldest","largest"] = "latest",
    limit: int = Query(20, ge=1, le=100), offset: int = Query(0, ge=0, le=100000), db: AsyncSession = Depends(get_db)):
    no_store(response)
    query = select(Image, FuelStation.name, AvailabilityReport.moderation_state).join(FuelStation, FuelStation.id == Image.station_id).join(AvailabilityReport, AvailabilityReport.id == Image.report_id)
    if station_id:
        query = query.where(Image.station_id == station_id)
    query = query.where(Image.deleted_at.is_(None))
    if state == "PENDING":
        query = query.where(Image.deletion_requested_at.is_not(None))
    elif state:
        query = query.where(Image.deletion_requested_at.is_(None),
                            Image.moderation_state == ("VISIBLE" if state == "ACTIVE" else "HIDDEN"))
    ordering = {"oldest": Image.uploaded_at.asc(), "largest": Image.file_size_bytes.desc(),
                "latest": Image.uploaded_at.desc()}[sort]
    rows = (await db.execute(query.order_by(ordering, Image.id.desc()).limit(limit + 1).offset(offset))).all()
    return page([dict(id=i.id, report_id=i.report_id, station_id=i.station_id, station_name=name,
        contributor_id=i.user_id, uploaded_at=i.uploaded_at, moderation_state=i.moderation_state,
        moderation_reason=i.moderation_reason, report_moderation_state=parent,
        file_size_bytes=i.file_size_bytes, deletion_pending=bool(i.deletion_requested_at),
        image_url=None if i.deletion_requested_at else f"{settings.API_V1_STR}/admin/evidence/{i.id}/image") for i, name, parent in rows], limit, offset)


class DeleteRequest(ModerationReason):
    confirm_id: uuid.UUID


@admin.get("/storage")
async def usage(response: Response, db: AsyncSession = Depends(get_db)):
    no_store(response)
    pending = Image.deletion_requested_at.is_not(None)
    total, count, hidden, waiting = (await db.execute(select(
        func.coalesce(func.sum(Image.file_size_bytes), 0), func.count(Image.id),
        func.count(case((Image.moderation_state == "HIDDEN", 1))),
        func.count(case((pending, 1)))).where(Image.deleted_at.is_(None)))).one()
    percent = 100 * int(total) / settings.STORAGE_CAPACITY
    return dict(bytes=int(total), capacity=settings.STORAGE_CAPACITY, margin=settings.STORAGE_MARGIN,
                remaining=max(0, settings.STORAGE_CAPACITY-int(total)), percent=percent,
                active=count-hidden, hidden=hidden-waiting, pending=waiting,
                average=int(total)//count if count else 0, checked_at=datetime.now(timezone.utc),
                level="critical" if percent >= settings.STORAGE_CRITICAL else
                "warning" if percent >= settings.STORAGE_WARNING else "normal")


@admin.post("/evidence/{image_id}/delete", response_model=ActionResult)
async def delete_evidence(image_id: uuid.UUID, request: DeleteRequest,
    administrator: User = Depends(get_administrator), db: AsyncSession = Depends(get_db),
    storage=Depends(get_image_storage)):
    if request.confirm_id != image_id:
        raise HTTPException(422, "Confirm the selected photograph")
    locked = select(Image).where(Image.id == image_id).with_for_update().execution_options(populate_existing=True)
    image = await db.scalar(locked)
    if image is None:
        raise HTTPException(404, "Evidence not found")
    if not image.deletion_requested_at:
        audit(db, administrator, "DELETE_REQUEST", "EVIDENCE", image.id,
              {"state": image.moderation_state}, {"state": "PENDING"}, request.reason)
        image.deletion_requested_by = administrator.id
        image.deletion_reason = request.reason
        image.deletion_requested_at = datetime.now(timezone.utc)
        image.moderation_state = "HIDDEN"
        await db.commit()
        image = await db.scalar(locked)
    if not image.deleted_at:
        if image.storage_bucket != getattr(storage, "bucket", "local"):
            raise HTTPException(409, "Storage target mismatch. Deletion pending.")
        try:
            await run_in_threadpool(storage.delete, image.storage_path)
        except (OSError, ValueError):
            raise HTTPException(503, "Deletion pending. Retry after checking storage.") from None
        image.deleted_at = datetime.now(timezone.utc)
        audit(db, administrator, "DELETE_COMPLETE", "EVIDENCE", image.id,
              {"state": "PENDING"}, {"state": "DELETED", "bytes": image.file_size_bytes}, request.reason)
        await db.commit()
    return dict(id=image_id, state="DELETED")


@admin.post("/evidence/{image_id}/{action}", response_model=ActionResult)
async def moderate_evidence(image_id: uuid.UUID, action: Literal["hide", "restore"], request: ModerationReason,
    administrator: User = Depends(get_administrator), db: AsyncSession = Depends(get_db)):
    image = await db.scalar(select(Image).where(Image.id == image_id).with_for_update())
    if image is None:
        raise HTTPException(404, "Evidence not found")
    if image.deletion_requested_at:
        raise HTTPException(409, "Deletion cannot be reversed")
    visibility_change(db, image, administrator, action == "restore", request.reason, "EVIDENCE")
    await db.commit()
    return dict(id=image.id, state=image.moderation_state)


@admin.get("/evidence/{image_id}/image")
async def review_image(image_id: uuid.UUID, db: AsyncSession = Depends(get_db), storage=Depends(get_image_storage)):
    image = await db.get(Image, image_id)
    if image is None or image.deletion_requested_at:
        raise HTTPException(404, "Image not found")
    try:
        content = await run_in_threadpool(storage.read, image.storage_path)
    except (OSError, ValueError) as error:
        raise HTTPException(404, "Image not found") from error
    return Response(content=content, media_type=image.mime_type, headers={"Cache-Control": "private, no-store", "Vary": "Authorization"})


@admin.get("/audit", response_model=AdminPage)
async def audit_history(response: Response, q: str = Query("", max_length=100), limit: int = Query(20, ge=1, le=100),
    offset: int = Query(0, ge=0, le=100000), db: AsyncSession = Depends(get_db)):
    no_store(response)
    query = select(ModerationAudit)
    if q.strip():
        query = query.where(or_(*(cast(column, String).icontains(q.strip(), autoescape=True) for column in
            (ModerationAudit.action, ModerationAudit.reason, ModerationAudit.administrator_id,
             ModerationAudit.target_id, ModerationAudit.target_type))))
    rows = (await db.scalars(query.order_by(ModerationAudit.created_at.desc(), ModerationAudit.id.desc()).limit(limit + 1).offset(offset))).all()
    return page([dict(id=a.id, administrator_id=a.administrator_id, source=a.source, action=a.action,
        target_type=a.target_type, target_id=a.target_id, previous_state=a.previous_state,
        outcome="COMMITTED", new_state=a.new_state, reason=a.reason, created_at=a.created_at) for a in rows], limit, offset)


router.include_router(admin)
