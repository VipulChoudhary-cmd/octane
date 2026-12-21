"""Phase 8 public station reads and JWT-owned contribution reads."""
import uuid
from fastapi import APIRouter, Depends, Query, Response
from geoalchemy2 import Geometry
from geoalchemy2.functions import ST_X, ST_Y
from sqlalchemy import cast, func, select
from sqlalchemy.dialects.postgresql import JSONB
from sqlalchemy.ext.asyncio import AsyncSession
from app.api.deps import get_current_user, get_db
from app.core.config import settings
from app.models import AvailabilityReport as Report, FuelStation as Station, Image, User, OsmStationSource
from app.schemas.history import ContributionStats, EvidencePage, HistoryStation, ReportPage, StationDetails, StationPage
from app.services.contribution_history import evidence_page, public_images, public_reports, reports_page, require_station, station_fuels, scope
from app.services.station_discovery import utc_now
from app.services.station_facilities import facility_checklist_for_sources
from app.services.ev_charging import charging_metadata

router = APIRouter()


def no_store(response: Response):
    response.headers["Cache-Control"] = "private, no-store"
    response.headers["Vary"] = "Authorization"


@router.get("/stations/{station_id}", response_model=StationDetails)
async def station_details(station_id: uuid.UUID, db: AsyncSession = Depends(get_db)):
    station, lat, lon = await require_station(db, station_id)
    now = utc_now()
    fuels = await station_fuels(db, [station_id], now)
    counts = (await db.execute(select(
        select(func.count(Report.id)).where(Report.station_id == station_id, public_reports()).scalar_subquery(),
        select(func.count(Image.id)).join(Report, Report.id == Image.report_id)
            .where(Image.station_id == station_id, Report.station_id == station_id, public_images()).scalar_subquery(),
        select(func.jsonb_agg(func.jsonb_build_object(
            'element_type', OsmStationSource.element_type, 'element_id', OsmStationSource.element_id,
            'version', OsmStationSource.version, 'tags', OsmStationSource.tags), type_=JSONB))
            .where(OsmStationSource.station_id == station_id).scalar_subquery(),
    ))).one()
    return StationDetails(id=station.id, name=station.name, brand=station.operator,
        address=station.address, locality=station.city, latitude=lat, longitude=lon,
        verification_status=station.verification_status, is_verified=station.is_verified,
        source=station.source, created_at=station.created_at, updated_at=station.updated_at,
        fuel_types=fuels[station_id], evaluated_at=now,
        freshness_policy=dict(fresh_minutes=settings.FRESHNESS_FRESH_MINUTES,
            recent_hours=settings.FRESHNESS_RECENT_HOURS, stale_hours=settings.FRESHNESS_STALE_HOURS),
        report_count=counts[0], evidence_count=counts[1], facilities=facility_checklist_for_sources(counts[2] or []),
        **charging_metadata(counts[2] or [], any(f.category=='ELECTRIC' for f in fuels[station_id]),station_id))


@router.get("/stations/{station_id}/reports", response_model=ReportPage)
async def public_history(station_id: uuid.UUID, fuel_type_id: uuid.UUID | None = None,
    limit: int = Query(20, ge=1, le=100), offset: int = Query(0, ge=0, le=100000),
    db: AsyncSession = Depends(get_db)):
    await require_station(db, station_id)
    return await reports_page(db, [Report.station_id == station_id, public_reports()], limit, offset, fuel_type_id)


@router.get("/stations/{station_id}/evidence", response_model=EvidencePage)
async def public_evidence(station_id: uuid.UUID,
    limit: int = Query(20, ge=1, le=100), offset: int = Query(0, ge=0, le=100000),
    db: AsyncSession = Depends(get_db)):
    await require_station(db, station_id)
    return await evidence_page(db, [Report.station_id == station_id, public_reports()], limit, offset)


@router.get("/users/me/stats", response_model=ContributionStats)
async def stats(response: Response, user: User = Depends(get_current_user), db: AsyncSession = Depends(get_db)):
    no_store(response)
    counts = (await db.execute(select(
        select(func.count(Report.id)).where(Report.user_id == user.id).scalar_subquery(),
        select(func.count(Station.id)).where(Station.created_by == user.id).scalar_subquery(),
        select(func.count(Image.id)).where(Image.user_id == user.id, Image.deletion_requested_at.is_(None)).scalar_subquery(),
    ))).one()
    return ContributionStats(reports=counts[0], stations=counts[1], evidence=counts[2])


@router.get("/users/me/reports", response_model=ReportPage)
async def my_reports(response: Response, limit: int = Query(20, ge=1, le=100),
    offset: int = Query(0, ge=0, le=100000), user: User = Depends(get_current_user), db: AsyncSession = Depends(get_db)):
    no_store(response)
    return await reports_page(db, [Report.user_id == user.id], limit, offset, private=True)


@router.get("/users/me/evidence", response_model=EvidencePage)
async def my_evidence(response: Response, limit: int = Query(20, ge=1, le=100),
    offset: int = Query(0, ge=0, le=100000), user: User = Depends(get_current_user), db: AsyncSession = Depends(get_db)):
    no_store(response)
    return await evidence_page(db, [Image.user_id == user.id], limit, offset, private=True)


@router.get("/users/me/stations", response_model=StationPage)
async def my_stations(response: Response, limit: int = Query(20, ge=1, le=100),
    offset: int = Query(0, ge=0, le=100000), user: User = Depends(get_current_user), db: AsyncSession = Depends(get_db)):
    no_store(response)
    rows = (await db.execute(select(Station,
        ST_Y(cast(Station.location, Geometry(srid=4326))), ST_X(cast(Station.location, Geometry(srid=4326))))
        .where(Station.created_by == user.id).order_by(Station.created_at.desc(), Station.id.desc())
        .limit(limit + 1).offset(offset))).all()
    more = len(rows) > limit
    rows = rows[:limit]
    fuels = await station_fuels(db, [s.id for s, _, _ in rows], utc_now())
    return StationPage(items=[HistoryStation(id=s.id, name=s.name, brand=s.operator,
        address=s.address, locality=s.city, latitude=lat, longitude=lon,
        verification_status=s.verification_status, is_verified=s.is_verified, source=s.source,
        created_at=s.created_at, fuel_types=fuels[s.id]) for s, lat, lon in rows],
        limit=limit, offset=offset, has_more=more)
