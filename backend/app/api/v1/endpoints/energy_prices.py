from fastapi import APIRouter, Response
from app.schemas.energy_prices import PriceBook
from app.services.energy_prices import price_book

router=APIRouter()


@router.get('/energy/prices',response_model=PriceBook)
async def prices(response: Response):
    response.headers['Cache-Control']='public, max-age=3600'
    return await price_book()
