"""Reasoned admin commands. No community endpoint accepts an override flag."""
from datetime import datetime, timedelta, timezone
from uuid import UUID

from fastapi import APIRouter, Depends, Header, HTTPException, Query, Response
from geoalchemy2.elements import WKTElement
from geoalchemy2.functions import ST_Distance
from pydantic import BaseModel, Field, model_validator
from sqlalchemy import func, or_, select, cast, String
from sqlalchemy.ext.asyncio import AsyncSession

from app.api.deps import get_administrator, get_db
from app.api.v1.endpoints.history import no_store
from app.api.v1.endpoints.reports import _lock_fuel
from app.core.config import settings
from app.models import AvailabilityReport as Report, AvailabilityReportItem as Item, FuelStation, FuelType, StationFuelType, User
from app.models.reliability import ModerationAudit
from app.models.station_current_availability import StationCurrentAvailabilityView as Current
from app.schemas.moderation import ModerationReason
from app.schemas.report import FuelEntry
from app.services.contribution_reliability import replay, record_receipt, station_write_lock
from app.services.moderation import audit, locked_station
from app.services.station_contributions import check_scope, point

router = APIRouter(prefix="/admin", dependencies=[Depends(get_administrator)])
actor = Depends(get_administrator)
session = Depends(get_db)
receipt = Header(alias="Idempotency-Key")


class Fix(BaseModel):
    latitude: float = Field(ge=-90, le=90)
    longitude: float = Field(ge=-180, le=180)
    gps_accuracy_meters: float = Field(ge=0, allow_inf_nan=False)


class Update(ModerationReason):
    station_id: UUID
    items: list[FuelEntry] = Field(min_length=1, max_length=9)
    allow_duplicate: bool = Field(default=False, strict=True)
    location: Fix | None = None

    @model_validator(mode="after")
    def distinct(self):
        if len({i.fuel_type_id for i in self.items}) != len(self.items):
            raise ValueError("Select a fuel only once")
        return self


class Confirm(ModerationReason):
    station_id: UUID
    report_id: UUID
    fuel_type_id: UUID


class Result(BaseModel):
    station_id: UUID
    reports: list[dict] = Field(default_factory=list)


class StationEdit(ModerationReason):
    name: str = Field(min_length=2, max_length=255)
    brand: str = Field(max_length=128)
    address: str = Field(max_length=500)
    city: str = Field(min_length=1, max_length=100)
    state: str = Field(min_length=1, max_length=100)
    country: str = Field(min_length=1, max_length=100)
    postal_code: str | None = Field(None, max_length=20)
    latitude: float = Field(ge=-90, le=90)
    longitude: float = Field(ge=-180, le=180)


class Create(StationEdit):
    fuel_type_ids: list[UUID] = Field(default_factory=list, max_length=100)


class Change(ModerationReason):
    active: bool = Field(strict=True)


async def save(db, user, op, key, request, result):
    record_receipt(db, user.id, op, key, request, result)
    await db.commit()
    return result


async def active_product(db, station_id, fuel_id):
    await _lock_fuel(db, station_id, fuel_id)
    if await db.get(FuelStation, station_id) is None:
        raise HTTPException(404, "Station not found")
    # The production runtime has read-only access to the global fuel catalog.
    supported = await db.scalar(select(StationFuelType.station_id).join(FuelType).join(
        FuelStation, FuelStation.id == StationFuelType.station_id).where(
        FuelStation.active, FuelType.is_active, StationFuelType.is_available_product,
        StationFuelType.station_id == station_id, StationFuelType.fuel_type_id == fuel_id
    ).with_for_update(read=True, of=(StationFuelType, FuelStation)))
    if not supported:
        raise HTTPException(422, "Choose an active station and an offered fuel")


@router.post("/availability", status_code=201)
async def update(request: Update, key: UUID = receipt, user: User = actor, db: AsyncSession = session):
    prior = await replay(db, user.id, "ADMIN_UPDATE", key, request)
    if prior is not None:
        return prior
    sid = request.station_id
    results = {}
    for entry in sorted(request.items, key=lambda e: e.fuel_type_id):
        fid, status = entry.fuel_type_id, entry.availability_status.value
        await active_product(db, sid, fid)
        recent = await db.scalar(select(Report.id).join(Item).where(
            Report.station_id == sid, Report.user_id == user.id, Item.fuel_type_id == fid,
            Item.status == status, Report.reported_at >= datetime.now(timezone.utc) -
            timedelta(minutes=settings.DUPLICATE_REPORT_WINDOW_MINUTES)).limit(1))
        if recent and not request.allow_duplicate:
            raise HTTPException(409, "Recent matching update. Explicitly allow a repeat if necessary.")
        previous = await db.get(Current, (sid, fid))
        fix = request.location
        distance = None
        if fix:
            distance = await db.scalar(select(ST_Distance(FuelStation.location, point(
                fix.latitude, fix.longitude))).where(FuelStation.id == sid))
        report = Report(station_id=sid, user_id=user.id, verification_status="ADMIN",
            report_location=WKTElement(f"POINT({fix.longitude} {fix.latitude})", srid=4326) if fix else None,
            gps_accuracy_meters=fix.gps_accuracy_meters if fix else None,
            verification_distance_meters=distance)
        report.items.append(Item(fuel_type_id=fid, status=status))
        db.add(report)
        await db.flush()
        row = dict(id=str(report.id), fuel_type_id=str(fid), availability_status=status,
                   verification_status="ADMIN", station_id=str(sid))
        audit(db, user, "ADMIN_UPDATE", "REPORT", report.id,
              dict(status=previous.fuel_status if previous else "UNKNOWN",
                   report_id=str(previous.report_id) if previous else None),
              dict(**row, duplicate_override=bool(recent), location_supplied=bool(fix)), request.reason)
        current = await db.get(Current, (sid, fid), populate_existing=True)
        if current is None:
            raise HTTPException(500, "Current availability could not be refreshed")
        results[fid] = dict(**row, current_availability=dict(
            availability_status=current.fuel_status, reported_at=current.reported_at.isoformat(),
            freshness=current.freshness))
    return await save(db, user, "ADMIN_UPDATE", key, request,
                      Result(station_id=sid, reports=[results[e.fuel_type_id] for e in request.items]))


@router.post("/confirmations", status_code=201)
async def confirm(request: Confirm, key: UUID = receipt, user: User = actor, db: AsyncSession = session):
    prior = await replay(db, user.id, "ADMIN_CONFIRM", key, request)
    if prior is not None:
        return prior
    sid, fid = request.station_id, request.fuel_type_id
    await active_product(db, sid, fid)
    report = await db.get(Report, request.report_id, with_for_update=True)
    current = await db.get(Current, (sid, fid))
    if not report or not current or current.report_id != report.id or current.fuel_status == "UNKNOWN":
        raise HTTPException(409, "Report changed. Refresh the station.")
    if await db.scalar(select(ModerationAudit.id).where(
        ModerationAudit.action == "ADMIN_CONFIRM", ModerationAudit.target_id == report.id,
        ModerationAudit.administrator_id == user.id,
        ModerationAudit.new_state["fuel_type_id"].astext == str(fid)).limit(1)):
        raise HTTPException(409, "Already confirmed administratively")
    audit(db, user, "ADMIN_CONFIRM", "REPORT", report.id, {},
          dict(fuel_type_id=str(fid), station_id=str(sid), status=current.fuel_status,
               own=report.user_id == user.id), request.reason)
    return await save(db, user, "ADMIN_CONFIRM", key, request, Result(station_id=sid))


@router.get("/overview")
async def overview(response: Response, db: AsyncSession = session):
    no_store(response)
    cutoff = datetime.now(timezone.utc) - timedelta(days=7)
    return dict(stations=await db.scalar(select(func.count()).select_from(FuelStation).where(FuelStation.active)),
        users=await db.scalar(select(func.count()).select_from(User)),
        reports=await db.scalar(select(func.count()).select_from(Report).where(Report.reported_at >= cutoff)),
        actions=await db.scalar(select(func.count()).select_from(ModerationAudit).where(ModerationAudit.created_at >= cutoff)),
        postgis=await db.scalar(select(func.PostGIS_Lib_Version())))


@router.get("/users")
async def users(response: Response, q: str = Query("", max_length=100), limit: int = Query(20, ge=1, le=100),
                offset: int = Query(0, ge=0, le=100000), db: AsyncSession = session):
    no_store(response)
    query = select(User)
    if q.strip():
        query = query.where(or_(*(f.icontains(q.strip(), autoescape=True)
                                for f in (User.name, User.role, cast(User.id, String)))))
    rows = (await db.scalars(query.order_by(User.name, User.id).offset(offset).limit(limit+1))).all()
    return dict(items=[dict(id=u.id, name=u.name, role=u.role, suspended=u.suspended,
                            created_at=u.created_at) for u in rows[:limit]], has_more=len(rows)>limit)


@router.post("/users/{uid}/status")
async def status(uid: UUID, request: Change, user: User = actor, db: AsyncSession = session):
    if uid == user.id:
        raise HTTPException(409, "Cannot change your own access")
    target = await db.get(User, uid, with_for_update=True)
    if not target:
        raise HTTPException(404, "Account not found")
    if target.role == "ADMIN":
        raise HTTPException(409, "Revoke administrator privileges through the trusted role CLI first")
    audit(db, user, "USER_ACCESS", "USER", uid, {"active": not target.suspended},
          {"active": request.active}, request.reason)
    target.suspended = not request.active
    await db.commit()
    return {"active": request.active}


@router.post("/stations/{sid}/status")
async def station_status(sid: UUID, request: Change, user: User = actor, db: AsyncSession = session):
    station = await locked_station(db, sid, write_catalog=True)
    audit(db, user, "STATION_ACCESS", "STATION", sid, {"active": station.active},
          {"active": request.active}, request.reason)
    station.active = request.active
    await db.commit()
    return {"active": request.active}


def write_metadata(station, request):
    for name in ("name","address","city","state","country","postal_code"):
        setattr(station, name, getattr(request, name))
    station.operator = request.brand
    station.location = WKTElement(f"POINT({request.longitude} {request.latitude})", srid=4326)


@router.post("/stations", status_code=201)
async def create(request: Create, key: UUID = receipt, user: User = actor, db: AsyncSession = session):
    previous = await replay(db, user.id, "ADMIN_CREATE", key, request)
    if previous is not None:
        return previous
    check_scope(request.latitude, request.longitude)
    await station_write_lock(db)
    ids = request.fuel_type_ids
    if len(set(ids)) != len(ids) or len(ids) != await db.scalar(select(func.count()).select_from(
            FuelType).where(FuelType.id.in_(ids), FuelType.is_active)):
        raise HTTPException(422, "Choose distinct active fuels")
    station = FuelStation(source="ADMIN", created_by=user.id)
    write_metadata(station, request)
    db.add(station)
    await db.flush()
    for fid in ids:
        db.add(StationFuelType(station_id=station.id, fuel_type_id=fid))
    audit(db, user, "STATION_CREATE", "STATION", station.id, {},
          request.model_dump(mode="json", exclude={"reason"}), request.reason)
    return await save(db, user, "ADMIN_CREATE", key, request, Result(station_id=station.id))


@router.patch("/stations/{sid}")
async def edit(sid: UUID, request: StationEdit, user: User = actor, db: AsyncSession = session):
    check_scope(request.latitude, request.longitude)
    station = await locked_station(db, sid, write_catalog=True)
    old = {k:getattr(station,k) for k in ("name","address","city","state","country","postal_code")}
    from geoalchemy2.shape import to_shape
    coords = to_shape(station.location)
    old.update(brand=station.operator, latitude=coords.y, longitude=coords.x)
    write_metadata(station, request)
    audit(db, user, "STATION_EDIT", "STATION", sid, old, request.model_dump(exclude={"reason"}), request.reason)
    await db.commit()
    return {"station_id": sid}
