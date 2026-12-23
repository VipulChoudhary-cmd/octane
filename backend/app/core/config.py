"""Application configuration management with Pydantic Settings."""

from pathlib import Path
import tempfile
from typing import List, Literal
from pydantic import Field, model_validator
from pydantic_settings import BaseSettings, SettingsConfigDict
from app.core.constants import (
    DEFAULT_DUPLICATE_WARNING_DISTANCE_M,
    DEFAULT_MAX_ACCEPTABLE_GPS_ACCURACY_M,
    DEFAULT_POSSIBLE_DISTANCE_M,
    DEFAULT_VERIFIED_DISTANCE_M,
    DEFAULT_SEARCH_RADIUS_M,
    VerificationStatus,
)
from app.core.geography import MAHARASHTRA_BOUNDS, MAHARASHTRA_LATITUDE, MAHARASHTRA_LONGITUDE


SUPABASE_CA = Path(__file__).with_name("supabase-prod-ca-2021.crt")


class Settings(BaseSettings):
    model_config = SettingsConfigDict(
        env_file=(str(Path(__file__).resolve().parents[3] / ".env"), ".env"),
        env_file_encoding="utf-8",
        case_sensitive=True,
        hide_input_in_errors=True, extra="ignore"
    )

    # Application
    PROJECT_NAME: str = "Octane Fuel Platform"
    ENVIRONMENT: Literal["development", "test", "production"] = "development"
    DEBUG: bool = True
    ENERGY_PRICE_REFRESH_ENABLED: bool = True
    PLACE_SEARCH_ENABLED: bool = False
    PLACE_SEARCH_PHOTON_URL: str = 'https://photon.komoot.io/api/'
    API_V1_STR: str = "/api/v1"
    BACKEND_HOST: str = "0.0.0.0"
    BACKEND_PORT: int = 8000

    # PostgreSQL / PostGIS Database
    POSTGRES_SERVER: str = "localhost"
    POSTGRES_PORT: int = 5432
    POSTGRES_USER: str = "postgres"
    POSTGRES_PASSWORD: str = "postgres"
    POSTGRES_DB: str = "octane"
    DATABASE_URL: str = Field(default="postgresql+asyncpg://postgres:postgres@localhost:5432/octane", repr=False)
    SYNC_DATABASE_URL: str = "postgresql://postgres:postgres@localhost:5432/octane"

    # Supabase Auth only. Empty configuration fails closed on protected routes.
    SUPABASE_URL: str = ""
    SUPABASE_JWT_ALGORITHM: Literal["ES256", "RS256", "HS256"] = "ES256"
    SUPABASE_JWT_AUDIENCE: str = "authenticated"
    # Backend only, needed exclusively for projects still using legacy HS256.
    SUPABASE_JWT_SECRET: str = Field(default="", repr=False)

    # --------------------------------------------------------------------------
    # Configurable Geographic & Spatial Verification Thresholds (in meters)
    # --------------------------------------------------------------------------
    VERIFIED_DISTANCE_M: float = DEFAULT_VERIFIED_DISTANCE_M
    POSSIBLE_DISTANCE_M: float = DEFAULT_POSSIBLE_DISTANCE_M
    DUPLICATE_WARNING_DISTANCE_M: float = DEFAULT_DUPLICATE_WARNING_DISTANCE_M
    # Per-user accidental-repeat guard.
    DUPLICATE_REPORT_WINDOW_MINUTES: int = 5
    DEFAULT_SEARCH_RADIUS_M: float = Field(default=DEFAULT_SEARCH_RADIUS_M, gt=0, allow_inf_nan=False)
    MAX_SEARCH_RADIUS_M: float = Field(default=100000.0, gt=0, allow_inf_nan=False)
    MAX_ACCEPTABLE_GPS_ACCURACY_M: float = DEFAULT_MAX_ACCEPTABLE_GPS_ACCURACY_M

    # Station contribution policy is independent of availability-report rules.
    STATION_MAX_GPS_ACCURACY_M: float = Field(default=35.0, gt=0, allow_inf_nan=False)
    STATION_MAX_EFFECTIVE_DISTANCE_M: float = Field(default=150.0, gt=0, allow_inf_nan=False)
    STATION_DUPLICATE_STRONG_M: float = Field(default=30.0, gt=0, allow_inf_nan=False)
    STATION_DUPLICATE_REVIEW_M: float = Field(default=100.0, gt=0, allow_inf_nan=False)
    # Maharashtra-wide service envelope, not an administrative boundary.
    # OSM imports use the state administrative area.
    STATION_SCOPE_SOUTH: float = Field(default=MAHARASHTRA_BOUNDS[0], ge=-90, le=90, allow_inf_nan=False)
    STATION_SCOPE_NORTH: float = Field(default=MAHARASHTRA_BOUNDS[2], ge=-90, le=90, allow_inf_nan=False)
    STATION_SCOPE_WEST: float = Field(default=MAHARASHTRA_BOUNDS[1], ge=-180, le=180, allow_inf_nan=False)
    STATION_SCOPE_EAST: float = Field(default=MAHARASHTRA_BOUNDS[3], ge=-180, le=180, allow_inf_nan=False)

    OSM_OVERPASS_ENDPOINT: str = "https://overpass-api.de/api/interpreter"
    OSM_USER_AGENT: str = "Octane-Navi-Mumbai/0.1 (local administrative OSM import)"
    # Public non-commercial service; all workers share a database rate gate.
    DIRECTIONS_OSRM_BASE_URL: str = 'https://routing.openstreetmap.de/routed-car/route/v1/driving'

    @model_validator(mode="after")
    def validate_station_policy(self):
        if self.STATION_SCOPE_SOUTH >= self.STATION_SCOPE_NORTH or self.STATION_SCOPE_WEST >= self.STATION_SCOPE_EAST:
            raise ValueError("Station development boundary must have ordered bounds")
        if self.STATION_DUPLICATE_STRONG_M > self.STATION_DUPLICATE_REVIEW_M:
            raise ValueError("Strong duplicate radius must not exceed review radius")
        return self

    # Local evidence storage is intended for development deployments. Docker Compose
    # mounts this path to a named volume so uploads survive backend container changes.
    IMAGE_STORAGE_DIR: str = str(Path(tempfile.gettempdir()) / "octane" / "uploads")
    IMAGE_MAX_FILE_SIZE_BYTES: int = 8 * 1024 * 1024
    IMAGE_MAX_PIXELS: int = 40_000_000
    IMAGE_ALLOWED_MIME_TYPES: List[str] = ["image/jpeg", "image/png", "image/webp"]

    STORAGE_PROVIDER: Literal["local", "supabase"] = "local"
    STORAGE_BUCKET: str = Field(default="octane-evidence", pattern=r"^[a-z][a-z0-9-]{1,62}$")
    STORAGE_SECRET: str = Field(default="", repr=False)
    STORAGE_CAPACITY: int = Field(default=1_000_000_000, gt=0)
    STORAGE_MARGIN: int = Field(default=50_000_000, ge=0)
    STORAGE_WARNING: int = 80
    STORAGE_CRITICAL: int = 95

    @model_validator(mode="after")
    def validate_deployment(self):
        import re
        from sqlalchemy.engine import make_url
        if not 0 < self.STORAGE_WARNING < self.STORAGE_CRITICAL <= 100 or self.STORAGE_MARGIN >= self.STORAGE_CAPACITY:
            raise ValueError("Invalid storage thresholds or margin")
        if self.STORAGE_PROVIDER == "supabase":
            if not self.STORAGE_SECRET or self.STORAGE_BUCKET == "local" or not re.fullmatch(r"https://[a-z0-9-]+[.]supabase[.]co", self.SUPABASE_URL):
                raise ValueError("Private storage credentials and project URL required")
        if self.ENVIRONMENT == "production":
            url = make_url(self.DATABASE_URL)
            if (self.DEBUG or self.STORAGE_PROVIDER != "supabase" or not url.password
                    or not url.host or not url.host.endswith((".supabase.com", ".supabase.co"))
                    or url.drivername != "postgresql+asyncpg" or url.query
                    or (self.SUPABASE_JWT_ALGORITHM == "HS256" and not self.SUPABASE_JWT_SECRET)):
                raise ValueError("Unsafe or incomplete production configuration")
        return self

    def connection_args(self):
        import ssl
        args = dict(timeout=8, command_timeout=20)
        if self.ENVIRONMENT == "production":
            args.update(ssl=ssl.create_default_context(cafile=str(SUPABASE_CA)),
                        server_settings={"search_path": "octane,extensions"})
        return args

    # Regional overview; GPS and selected-station cameras remain separate.
    INITIAL_LATITUDE: float = MAHARASHTRA_LATITUDE
    INITIAL_LONGITUDE: float = MAHARASHTRA_LONGITUDE
    INITIAL_ZOOM: float = 6.5

    # Freshness Decay Time Windows
    FRESHNESS_FRESH_MINUTES: int = Field(default=30, gt=0)
    FRESHNESS_RECENT_HOURS: int = Field(default=2, gt=0)
    FRESHNESS_STALE_HOURS: int = Field(default=6, gt=0)

    @model_validator(mode="after")
    def validate_discovery_policy(self):
        if not 0 < self.DEFAULT_SEARCH_RADIUS_M <= self.MAX_SEARCH_RADIUS_M:
            raise ValueError("Default radius must be positive and within the maximum")
        if not self.FRESHNESS_FRESH_MINUTES <= self.FRESHNESS_RECENT_HOURS * 60 <= self.FRESHNESS_STALE_HOURS * 60:
            raise ValueError("Freshness windows must be ordered")
        return self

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
