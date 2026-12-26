"""FastAPI application entry point."""

from contextlib import asynccontextmanager
from fastapi import Depends, FastAPI, Response
from sqlalchemy.ext.asyncio import AsyncSession
from fastapi.middleware.cors import CORSMiddleware
from app.core.config import settings
from app.api.v1.router import api_v1_router
from app.schemas.health import HealthResponse
from app.db.session import get_db
from app.api.v1.endpoints.health import get_health
from fastapi.responses import JSONResponse
from sqlalchemy.exc import IntegrityError, SQLAlchemyError


@asynccontextmanager
async def lifespan(app: FastAPI):
    # Application startup logic
    yield
    from app.db.session import engine
    await engine.dispose()


app = FastAPI(
    title=settings.PROJECT_NAME,
    version="0.1.0",
    description="Crowdsourced Fuel Station Mapping & Availability Platform Backend",
    openapi_url=None if settings.ENVIRONMENT == "production" else f"{settings.API_V1_STR}/openapi.json",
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


@app.exception_handler(SQLAlchemyError)
async def database_error(request, error):
    # Session dependency rolls back. Never return SQL, parameters or driver text.
    code = 500 if isinstance(error, IntegrityError) else 503
    return JSONResponse(status_code=code, content={"detail": "Could not save the contribution. Retry this submission with the same key."})


@app.get("/health", response_model=HealthResponse, tags=["Health"], summary="Root health probe")
async def root_health(response: Response, db: AsyncSession = Depends(get_db)) -> HealthResponse:
    """Readiness probe, including the essential database and spatial extension."""
    return await get_health(response=response, check_db=True, db=db)


@app.get("/ready", include_in_schema=False)
async def readiness(db: AsyncSession = Depends(get_db)):
    import asyncio
    from sqlalchemy import text
    try:
        ok = await asyncio.wait_for(db.scalar(text(
            "SELECT PostGIS_Version() IS NOT NULL AND version_num IN ('20261215_07','20261221_08','20261221_09','20261222_10','20261223_11') FROM alembic_version"
        )), timeout=8)
    except Exception:
        ok = False
    return JSONResponse({"ready": bool(ok)}, status_code=200 if ok else 503)


@app.middleware("http")
async def request_limits(request, call_next):
    if request.method in ("POST", "PUT", "PATCH", "DELETE"):
        maximum = settings.IMAGE_MAX_FILE_SIZE_BYTES + 65536 if request.url.path.endswith("/images") else 131072
        length = request.headers.get("content-length", "")
        if not length.isdecimal() or len(length) > 10:
            return JSONResponse({"detail": "Content length required"}, status_code=411)
        if int(length) > maximum:
            return JSONResponse({"detail": "Request too large"}, status_code=413)
    try:
        return await call_next(request)
    except (TimeoutError, OSError):
        return JSONResponse({"detail": "Service unavailable. Retry later."}, status_code=503)


# Mount v1 router
app.include_router(api_v1_router, prefix=settings.API_V1_STR)


if __name__ == "__main__":
    import uvicorn
    uvicorn.run("app.main:app", host=settings.BACKEND_HOST, port=settings.BACKEND_PORT, reload=settings.DEBUG)
