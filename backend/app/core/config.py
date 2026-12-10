"""Application configuration management with Pydantic Settings."""

from pathlib import Path
import tempfile
from typing import List, Literal
from pydantic import AnyHttpUrl, field_validator
from pydantic_settings import BaseSettings, SettingsConfigDict
from app.core.constants import (
    DEFAULT_DUPLICATE_WARNING_DISTANCE_M,
    DEFAULT_MAX_ACCEPTABLE_GPS_ACCURACY_M,
    DEFAULT_POSSIBLE_DISTANCE_M,
    DEFAULT_VERIFIED_DISTANCE_M,
    DEFAULT_SEARCH_RADIUS_M,
    NERUL_LATITUDE,
    NERUL_LONGITUDE,
    VerificationStatus,
)


class Settings(BaseSettings):
    model_config = SettingsConfigDict(
        env_file=(str(Path(__file__).resolve().parents[3] / ".env"), ".env"),
        env_file_encoding="utf-8",
        case_sensitive=True,
        extra="ignore"
    )

    # Application
    PROJECT_NAME: str = "Octane Fuel Platform"
    ENVIRONMENT: str = "development"
    DEBUG: bool = True
    API_V1_STR: str = "/api/v1"
    BACKEND_HOST: str = "0.0.0.0"
    BACKEND_PORT: int = 8000

    # PostgreSQL / PostGIS Database
    POSTGRES_SERVER: str = "localhost"
    POSTGRES_PORT: int = 5432
    POSTGRES_USER: str = "postgres"
    POSTGRES_PASSWORD: str = "postgres"
    POSTGRES_DB: str = "octane"
    DATABASE_URL: str = "postgresql+asyncpg://postgres:postgres@localhost:5432/octane"
    SYNC_DATABASE_URL: str = "postgresql://postgres:postgres@localhost:5432/octane"

    # Supabase Auth only. Empty configuration fails closed on protected routes.
    SUPABASE_URL: str = ""
    SUPABASE_JWT_ALGORITHM: Literal["ES256", "RS256", "HS256"] = "ES256"
    SUPABASE_JWT_AUDIENCE: str = "authenticated"
    # Backend only, needed exclusively for projects still using legacy HS256.
    SUPABASE_JWT_SECRET: str = ""

    # --------------------------------------------------------------------------
    # Configurable Geographic & Spatial Verification Thresholds (in meters)
    # --------------------------------------------------------------------------
    VERIFIED_DISTANCE_M: float = DEFAULT_VERIFIED_DISTANCE_M
    POSSIBLE_DISTANCE_M: float = DEFAULT_POSSIBLE_DISTANCE_M
    DUPLICATE_WARNING_DISTANCE_M: float = DEFAULT_DUPLICATE_WARNING_DISTANCE_M
    # Per-user accidental-repeat guard.
    DUPLICATE_REPORT_WINDOW_MINUTES: int = 5
    DEFAULT_SEARCH_RADIUS_M: float = DEFAULT_SEARCH_RADIUS_M
    MAX_SEARCH_RADIUS_M: float = 50000.0
    MAX_ACCEPTABLE_GPS_ACCURACY_M: float = DEFAULT_MAX_ACCEPTABLE_GPS_ACCURACY_M

    # Local evidence storage is intended for development deployments. Docker Compose
    # mounts this path to a named volume so uploads survive backend container changes.
    IMAGE_STORAGE_DIR: str = str(Path(tempfile.gettempdir()) / "octane" / "uploads")
    IMAGE_MAX_FILE_SIZE_BYTES: int = 8 * 1024 * 1024
    IMAGE_MAX_PIXELS: int = 40_000_000
    IMAGE_ALLOWED_MIME_TYPES: List[str] = ["image/jpeg", "image/png", "image/webp"]

    # Initial Map Anchors (Nerul, Navi Mumbai)
    INITIAL_LATITUDE: float = NERUL_LATITUDE
    INITIAL_LONGITUDE: float = NERUL_LONGITUDE
    INITIAL_ZOOM: float = 14.0

    # Freshness Decay Time Windows
    FRESHNESS_FRESH_MINUTES: int = 30
    FRESHNESS_RECENT_HOURS: int = 2
    FRESHNESS_STALE_HOURS: int = 6

    # CORS
    CORS_ORIGINS: List[str] = [
        "http://localhost:3000",
        "http://localhost:8000",
        "http://127.0.0.1:8000",
    ]

    def calculate_effective_distance(self, raw_distance_m: float, gps_accuracy_m: float) -> float:
        """
        Calculate effective distance between a report/image and station, factoring in GPS accuracy.
        The effective distance is raw spheroidal distance minus the GPS inaccuracy radius,
        floored at 0.0m.
        """
        accuracy = max(0.0, gps_accuracy_m)
        return max(0.0, raw_distance_m - accuracy)

    def evaluate_verification_status(
        self, raw_distance_m: float, gps_accuracy_m: float
    ) -> VerificationStatus:
        """
        Determines verification status using the configured thresholds and factoring GPS accuracy:
        - VERIFIED: effective distance <= VERIFIED_DISTANCE_M
        - POSSIBLE: effective distance <= POSSIBLE_DISTANCE_M
        - MISMATCH: effective distance > POSSIBLE_DISTANCE_M
        """
        effective_dist = self.calculate_effective_distance(raw_distance_m, gps_accuracy_m)
        if effective_dist <= self.VERIFIED_DISTANCE_M:
            return VerificationStatus.VERIFIED
        elif effective_dist <= self.POSSIBLE_DISTANCE_M:
            return VerificationStatus.POSSIBLE
        return VerificationStatus.MISMATCH


settings = Settings()
