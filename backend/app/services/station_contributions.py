"""Station-only geographic and duplicate policy; does not verify station existence."""

import unicodedata

from fastapi import HTTPException
from geoalchemy2 import Geography, Geometry
from geoalchemy2.functions import ST_DWithin, ST_Distance, ST_MakePoint, ST_SetSRID, ST_X, ST_Y
from sqlalchemy import cast, select, text
from app.services.external_ev import public_directory_sql
from sqlalchemy.ext.asyncio import AsyncSession

from app.core.config import settings
from app.models.fuel_station import FuelStation
from app.schemas.station import DuplicateStationCandidate


def point(latitude: float, longitude: float):
    return cast(ST_SetSRID(ST_MakePoint(longitude, latitude), 4326), Geography(srid=4326))


def check_scope(latitude: float, longitude: float) -> None:
    if not (settings.STATION_SCOPE_SOUTH <= latitude <= settings.STATION_SCOPE_NORTH
            and settings.STATION_SCOPE_WEST <= longitude <= settings.STATION_SCOPE_EAST):
        raise HTTPException(422, "Station is outside the supported Maharashtra service envelope")


def normalized(value: str) -> str:
    # Exact normalized identity is only an extra signal; proximity alone never blocks.
    return "".join(c for c in unicodedata.normalize("NFKC", value).casefold() if c.isalnum())


async def duplicate_candidates(
    db: AsyncSession, latitude: float, longitude: float, name: str, brand: str,
) -> list[DuplicateStationCandidate]:
    location = point(latitude, longitude)
    rows = (await db.execute(select(
        FuelStation.id, FuelStation.name, FuelStation.operator.label("brand"),
        FuelStation.address, FuelStation.verification_status, FuelStation.is_verified,
        FuelStation.source,
        ST_Y(cast(FuelStation.location, Geometry(srid=4326))).label("latitude"),
        ST_X(cast(FuelStation.location, Geometry(srid=4326))).label("longitude"),
        ST_Distance(FuelStation.location, location).label("distance_m"),
    ).where(ST_DWithin(FuelStation.location, location, settings.STATION_DUPLICATE_REVIEW_M), text(public_directory_sql('fuel_stations')))
        .order_by("distance_m", FuelStation.id))).all()
    candidates = []
    for row in rows:
        name_matches = bool(normalized(name)) and normalized(name) == normalized(row.name)
        brand_matches = bool(normalized(brand)) and normalized(brand) == normalized(row.brand)
        strong = row.distance_m <= settings.STATION_DUPLICATE_STRONG_M
        candidates.append(DuplicateStationCandidate(
            **row._mapping, strength="STRONG" if strong else "POSSIBLE",
            name_matches=name_matches, brand_matches=brand_matches,
            blocks_creation=strong and name_matches and brand_matches,
        ))
    return candidates
