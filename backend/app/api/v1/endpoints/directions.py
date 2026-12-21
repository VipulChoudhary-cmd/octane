import uuid

from fastapi import APIRouter, Depends, Response
from sqlalchemy.ext.asyncio import AsyncSession

from app.api.deps import get_db
from app.schemas.directions import DirectionsOrigin, DirectionsPreview
from app.services.contribution_history import require_station
from app.services.directions import preview_route

router = APIRouter()


@router.post('/stations/{station_id}/directions', response_model=DirectionsPreview)
async def directions(station_id: uuid.UUID, origin: DirectionsOrigin,
                     response: Response, db: AsyncSession = Depends(get_db)):
    response.headers['Cache-Control'] = 'private, no-store'
    station, latitude, longitude = await require_station(db, station_id)
    return await preview_route(db, station.id, origin,
                               DirectionsOrigin(latitude=latitude, longitude=longitude))
