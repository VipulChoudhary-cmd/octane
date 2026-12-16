"""Discovery metadata preserves the existing 30m/2h/6h availability policy."""

from datetime import datetime, timedelta, timezone

from sqlalchemy import and_, case

from app.core.config import settings


def utc_now() -> datetime:
    return datetime.now(timezone.utc)


def freshness_expression(reported_at, now):
    # A future or missing timestamp cannot establish fresh availability.
    return case(
        (reported_at.is_(None), None),
        (reported_at > now, None),
        (reported_at >= now - timedelta(minutes=settings.FRESHNESS_FRESH_MINUTES), "FRESH"),
        (reported_at >= now - timedelta(hours=settings.FRESHNESS_RECENT_HOURS), "RECENT"),
        (reported_at >= now - timedelta(hours=settings.FRESHNESS_STALE_HOURS), "AGING"),
        else_="STALE",
    )


def eligible_availability_join(offering, availability):
    # The existing view chooses the latest report per fuel. Writes already reject
    # MISMATCH. Do not promote an ineligible historical/imported row to availability.
    return and_(
        offering.station_id == availability.station_id,
        offering.fuel_type_id == availability.fuel_type_id,
        availability.report_verification.in_(["VERIFIED", "POSSIBLE", "ADMIN"]),
    )
