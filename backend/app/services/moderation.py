"""Reversible state transitions and audit writes in the caller's transaction."""
from datetime import datetime, timezone
from fastapi import HTTPException
from sqlalchemy import select
from app.models import FuelStation, FuelType, StationFuelType
from app.models.reliability import ModerationAudit
from app.services.contribution_reliability import station_write_lock


def audit(db, administrator, action, target_type, target_id, previous, current, reason, *, source="ADMIN_API"):
    db.add(ModerationAudit(administrator_id=administrator.id if administrator else None,
        source=source, action=action, target_type=target_type, target_id=target_id,
        previous_state=previous, new_state=current, reason=reason))


async def locked_station(db, station_id, *, write_catalog=False):
    if write_catalog:
        # Import planning, station creation and offering changes take this before
        # station/offering row locks, so a stale OSM plan cannot race a review.
        await station_write_lock(db)
    station = await db.scalar(select(FuelStation).where(FuelStation.id == station_id).with_for_update())
    if station is None:
        raise HTTPException(404, "Station not found")
    return station


async def change_fuel(db, station_id, fuel_id, active, administrator, reason):
    # Caller holds the station row, including suggestion approval. Reports hold
    # a share lock on the offering, so disabling cannot race a new report.
    fuel = await db.get(FuelType, fuel_id)
    if fuel is None or (active and not fuel.is_active):
        raise HTTPException(422, "Select an active catalog fuel")
    offering = await db.scalar(select(StationFuelType).where(
        StationFuelType.station_id == station_id, StationFuelType.fuel_type_id == fuel_id).with_for_update())
    previous = {"fuel_type_id": str(fuel_id), "active": offering.is_available_product if offering else None}
    if offering is None:
        if not active:
            raise HTTPException(404, "Fuel offering not found")
        offering = StationFuelType(station_id=station_id, fuel_type_id=fuel_id, is_available_product=True)
        db.add(offering)
    else:
        offering.is_available_product = active
    audit(db, administrator, "FUEL_ACTIVATE" if active else "FUEL_DISABLE", "FUEL_OFFERING", station_id,
          previous, {"fuel_type_id": str(fuel_id), "active": active}, reason)
    await db.flush()
    return offering


def visibility_change(db, target, administrator, visible, reason, target_type):
    previous = {"moderation_state": target.moderation_state}
    target.moderation_state = "VISIBLE" if visible else "HIDDEN"
    target.moderation_reason = reason
    target.moderated_by = administrator.id
    target.moderated_at = datetime.now(timezone.utc)
    audit(db, administrator, "RESTORE" if visible else "HIDE", target_type, target.id,
          previous, {"moderation_state": target.moderation_state}, reason)
