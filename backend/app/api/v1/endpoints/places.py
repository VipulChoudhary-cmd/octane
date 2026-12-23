from fastapi import APIRouter, Depends, Response
from sqlalchemy.ext.asyncio import AsyncSession
from app.api.deps import get_db
from app.schemas.place_search import PlaceSearchRequest, PlaceSearchResponse
from app.services.place_search import search_places

router = APIRouter()


@router.post('/places/search', response_model=PlaceSearchResponse)
async def search(request: PlaceSearchRequest, response: Response, db: AsyncSession = Depends(get_db)):
    # POST keeps address text out of URL/access logs; no user/GPS information is needed.
    response.headers['Cache-Control'] = 'private, no-store'
    return await search_places(db, request.query)
