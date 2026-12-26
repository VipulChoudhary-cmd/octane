"""Master router aggregating all v1 sub-routers."""

from fastapi import APIRouter
from app.api.v1.endpoints import fuel_types, health, history, images, profile, reports, stations
from app.api.v1.endpoints import moderation, operations
from app.api.v1.endpoints import directions
from app.api.v1.endpoints import crowd
from app.api.v1.endpoints import places
from app.api.v1.endpoints import energy_prices
from app.api.v1.endpoints import community_details

api_v1_router = APIRouter()

# Health router included under /health
api_v1_router.include_router(health.router, prefix="/health", tags=["Health & Diagnostics"])
api_v1_router.include_router(stations.router, prefix="/stations", tags=["Stations"])
api_v1_router.include_router(fuel_types.router, prefix="/fuel-types", tags=["Fuel catalog"])
api_v1_router.include_router(reports.router, prefix="/reports", tags=["Reports"])
api_v1_router.include_router(images.router, tags=["Images & Evidence"])
api_v1_router.include_router(profile.router, prefix="/users", tags=["Profile"])
api_v1_router.include_router(history.router, tags=["Station details & contribution history"])
api_v1_router.include_router(directions.router, tags=["In-app driving directions"])
api_v1_router.include_router(crowd.router, tags=["Crowd reports"])
api_v1_router.include_router(places.router, tags=["Location search"])
api_v1_router.include_router(energy_prices.router, tags=["Trip energy prices"])
api_v1_router.include_router(community_details.router, tags=["Community reported details"])
api_v1_router.include_router(operations.router, tags=["Administration"])
api_v1_router.include_router(moderation.router, tags=["Moderation & suggestions"])
