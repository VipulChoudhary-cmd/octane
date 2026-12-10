"""Master router aggregating all v1 sub-routers."""

from fastapi import APIRouter
from app.api.v1.endpoints import health, images, profile, reports, stations

api_v1_router = APIRouter()

# Health router included under /health
api_v1_router.include_router(health.router, prefix="/health", tags=["Health & Diagnostics"])
api_v1_router.include_router(stations.router, prefix="/stations", tags=["Stations"])
api_v1_router.include_router(reports.router, prefix="/reports", tags=["Reports"])
api_v1_router.include_router(images.router, tags=["Images & Evidence"])
api_v1_router.include_router(profile.router, prefix="/users", tags=["Profile"])
