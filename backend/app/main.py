"""FastAPI application entry point."""

from contextlib import asynccontextmanager
from datetime import datetime, timezone
from fastapi import FastAPI
from fastapi.middleware.cors import CORSMiddleware
from app.core.config import settings
from app.api.v1.router import api_v1_router
from app.schemas.health import HealthResponse


@asynccontextmanager
async def lifespan(app: FastAPI):
    # Application startup logic
    yield
    # Application shutdown logic


app = FastAPI(
    title=settings.PROJECT_NAME,
    version="0.1.0",
    description="Crowdsourced Fuel Station Mapping & Availability Platform Backend",
    openapi_url=f"{settings.API_V1_STR}/openapi.json",
    docs_url=f"{settings.API_V1_STR}/docs",
    redoc_url=f"{settings.API_V1_STR}/redoc",
    lifespan=lifespan,
)

# CORS Middleware configuration
app.add_middleware(
    CORSMiddleware,
    allow_origins=settings.CORS_ORIGINS,
    allow_credentials=True,
    allow_methods=["*"],
    allow_headers=["*"],
)


@app.get("/health", response_model=HealthResponse, tags=["Health"], summary="Root health probe")
async def root_health() -> HealthResponse:
    """Root health probe for container orchestrators and load balancers."""
    return HealthResponse(
        status="healthy",
        service="octane-backend",
        version="0.1.0",
        environment=settings.ENVIRONMENT,
        timestamp=datetime.now(timezone.utc),
        database_connected=None,
        postgis_available=None,
        spatial_thresholds={
            "verified_distance_m": settings.VERIFIED_DISTANCE_M,
            "possible_distance_m": settings.POSSIBLE_DISTANCE_M,
            "duplicate_warning_distance_m": settings.DUPLICATE_WARNING_DISTANCE_M,
            "default_search_radius_m": settings.DEFAULT_SEARCH_RADIUS_M,
            "max_acceptable_gps_accuracy_m": settings.MAX_ACCEPTABLE_GPS_ACCURACY_M,
            "anchor_nerul": {
                "latitude": settings.INITIAL_LATITUDE,
                "longitude": settings.INITIAL_LONGITUDE,
            },
        },
    )


# Mount v1 router
app.include_router(api_v1_router, prefix=settings.API_V1_STR)


if __name__ == "__main__":
    import uvicorn
    uvicorn.run("app.main:app", host=settings.BACKEND_HOST, port=settings.BACKEND_PORT, reload=settings.DEBUG)
