import uuid

from fastapi import APIRouter, Depends, Response, HTTPException
from sqlalchemy.ext.asyncio import AsyncSession

from app.api.deps import get_db
from app.schemas.directions import DirectionsOrigin, DirectionsPreview, TripDirectionsRequest
from app.core.config import settings
from app.services.contribution_history import require_station
from app.services.directions import preview_route
from app.services.route_stations import route_stations

router = APIRouter()


@router.post('/directions/trip', response_model=DirectionsPreview)
async def trip_directions(request: TripDirectionsRequest, response: Response,
                          db: AsyncSession = Depends(get_db)):
    response.headers['Cache-Control'] = 'private, no-store'
    target = request.destination
    if not (settings.STATION_SCOPE_SOUTH <= target.latitude <= settings.STATION_SCOPE_NORTH
            and settings.STATION_SCOPE_WEST <= target.longitude <= settings.STATION_SCOPE_EAST):
        raise HTTPException(422, 'Choose a trip destination within Maharashtra coverage.')
    route = await preview_route(db, request.trip_id, request.origin, target)
    # Trip IDs identify ephemeral requests, never create station or trip rows.
    return route.model_copy(update={'route_stations': await route_stations(db, route)})


@router.post('/stations/{station_id}/directions', response_model=DirectionsPreview)
async def directions(station_id: uuid.UUID, origin: DirectionsOrigin,
                     response: Response, db: AsyncSession = Depends(get_db)):
    response.headers['Cache-Control'] = 'private, no-store'
    station, latitude, longitude = await require_station(db, station_id)
    route = await preview_route(db, station.id, origin,
                               DirectionsOrigin(latitude=latitude, longitude=longitude))
    # Do not mutate the private routing cache; visibility is rechecked each read.
    return route.model_copy(update={'route_stations': await route_stations(db,route)})
