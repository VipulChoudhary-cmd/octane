"""Bounded read queries. Ownership/visibility precede pagination, items batch-load."""
from collections import defaultdict
from fastapi import HTTPException
from geoalchemy2 import Geometry
from geoalchemy2.functions import ST_X, ST_Y
from sqlalchemy import and_, cast, func, select
from app.core.config import settings
from app.models import AvailabilityReport as Report, AvailabilityReportItem as Item
from app.models import FuelStation as Station, FuelType, Image, StationFuelType as Offering
from app.models.station_current_availability import StationCurrentAvailabilityView as Current
from app.schemas.history import HistoryReport, HistoryEvidence, ReportFuel
from app.schemas.station import StationFuelAvailability
from app.services.external_ev import public_directory_sql
from sqlalchemy import text
from app.services.station_discovery import eligible_availability_join, freshness_expression


def scope():
    return (
        Station.active.is_(True),
        text(public_directory_sql('fuel_stations')),
        ST_Y(cast(Station.location, Geometry(srid=4326))).between(settings.STATION_SCOPE_SOUTH, settings.STATION_SCOPE_NORTH),
        ST_X(cast(Station.location, Geometry(srid=4326))).between(settings.STATION_SCOPE_WEST, settings.STATION_SCOPE_EAST),
    )


def public_reports():
    return and_(Report.verification_status.in_(["VERIFIED", "POSSIBLE", "ADMIN"]), Report.moderation_state == "VISIBLE")


def public_images():
    return and_(Image.moderation_state == "VISIBLE", public_reports())


async def require_station(db, station_id):
    station = (await db.execute(select(
        Station, ST_Y(cast(Station.location, Geometry(srid=4326))),
        ST_X(cast(Station.location, Geometry(srid=4326))),
    ).where(Station.id == station_id, *scope()))).one_or_none()
    if station is None:
        raise HTTPException(404, "Station not found")
    return station


async def station_fuels(db, station_ids, now):
    grouped = defaultdict(list)
    if not station_ids:
        return grouped
    rows = (await db.execute(select(
        Offering.station_id, FuelType.id, FuelType.name, FuelType.category,
        Current.fuel_status, Current.reported_at, Current.report_verification,
        freshness_expression(Current.reported_at, now).label("freshness"),
    ).select_from(Offering).join(FuelType, Offering.fuel_type_id == FuelType.id)
        .outerjoin(Current, eligible_availability_join(Offering, Current))
        .where(Offering.station_id.in_(station_ids), Offering.is_available_product.is_(True))
        .order_by(FuelType.display_order, FuelType.name, FuelType.id))).all()
    for row in rows:
        grouped[row.station_id].append(StationFuelAvailability(
            id=row.id, name=row.name, category=row.category,
            availability_status=row.fuel_status or "UNKNOWN",
            administrative=getattr(row, "report_verification", None) == "ADMIN", reported_at=row.reported_at, freshness=row.freshness))
    return grouped


async def report_items(db, report_ids, fuel_id=None):
    grouped = defaultdict(list)
    if report_ids:
        rows = (await db.execute(select(Item.report_id, Item.fuel_type_id, Item.status, FuelType.name)
            .join(FuelType, Item.fuel_type_id == FuelType.id).where(Item.report_id.in_(report_ids))
            .order_by(FuelType.display_order, FuelType.name, FuelType.id))).all()
        for row in rows:
            grouped[row.report_id].append(ReportFuel(fuel_type_id=row.fuel_type_id,
                fuel_name=row.name, availability_status=row.status,
                matches_filter=fuel_id is not None and row.fuel_type_id == fuel_id))
    return grouped


async def reports_page(db, clauses, limit, offset, fuel_id=None, *, private=False):
    if fuel_id is not None:
        if not await db.scalar(select(FuelType.id).where(FuelType.id == fuel_id)):
            raise HTTPException(422, "Unknown fuel type identifier")
        clauses = [*clauses, select(Item.id).where(Item.report_id == Report.id,
            Item.fuel_type_id == fuel_id).exists()]
    count_clauses = [Image.report_id == Report.id, Image.deletion_requested_at.is_(None)]
    if not private:
        count_clauses.extend([Image.moderation_state == "VISIBLE", public_reports()])
    evidence_count = select(func.count(Image.id)).where(*count_clauses).correlate(Report).scalar_subquery()
    rows = (await db.execute(select(Report, Station.name, evidence_count)
        .join(Station, Station.id == Report.station_id).where(*clauses)
        .order_by(Report.reported_at.desc(), Report.id.desc()).limit(limit + 1).offset(offset))).all()
    more = len(rows) > limit
    rows = rows[:limit]
    fuels = await report_items(db, [r.id for r, _, _ in rows], fuel_id)
    return dict(items=[HistoryReport(id=r.id, station_id=r.station_id, station_name=name,
        reported_at=r.reported_at, verification_status=r.verification_status,
        items=fuels[r.id], evidence_count=count, moderation_state=r.moderation_state,
        moderation_reason=r.moderation_reason if private else None,
        publicly_visible=r.moderation_state == "VISIBLE" and r.verification_status in ("VERIFIED", "POSSIBLE", "ADMIN")) for r, name, count in rows],
        limit=limit, offset=offset, has_more=more)


async def evidence_page(db, clauses, limit, offset, *, private=False):
    if not private:
        clauses = [*clauses, public_images()]
    rows = (await db.execute(select(Image, Report, Station.name)
        .join(Report, Report.id == Image.report_id).join(Station, Station.id == Report.station_id)
        .where(*clauses, Image.deletion_requested_at.is_(None), Image.station_id == Report.station_id)
        .order_by(Image.uploaded_at.desc(), Image.id.desc()).limit(limit + 1).offset(offset))).all()
    more = len(rows) > limit
    rows = rows[:limit]
    fuels = await report_items(db, [r.id for _, r, _ in rows])
    return dict(items=[HistoryEvidence(id=i.id, station_id=r.station_id, station_name=name,
        report_id=r.id, uploaded_at=i.uploaded_at,
        image_url=f"{settings.API_V1_STR}/images/{i.id}" if i.moderation_state == "VISIBLE" and r.moderation_state == "VISIBLE" and r.verification_status in ("VERIFIED", "POSSIBLE", "ADMIN") else None,
        reported_at=r.reported_at, moderation_state=i.moderation_state,
        moderation_reason=(i.moderation_reason or r.moderation_reason) if private else None,
        publicly_visible=i.moderation_state == "VISIBLE" and r.moderation_state == "VISIBLE" and r.verification_status in ("VERIFIED", "POSSIBLE", "ADMIN"),
        verification_status=r.verification_status, items=fuels[r.id]) for i, r, name in rows],
        limit=limit, offset=offset, has_more=more)
