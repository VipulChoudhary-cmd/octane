"""Fuel Station model with PostGIS spatial geography."""

import uuid
from datetime import datetime, timezone
from geoalchemy2 import Geography
from sqlalchemy import Boolean, DateTime, ForeignKey, String, Text
from sqlalchemy.dialects.postgresql import UUID
from sqlalchemy.orm import Mapped, mapped_column, relationship
from app.db.base import Base
from app.core.constants import StationVerificationStatus


class FuelStation(Base):
    __tablename__ = "fuel_stations"

    id: Mapped[uuid.UUID] = mapped_column(UUID(as_uuid=True), primary_key=True, default=uuid.uuid4)
    name: Mapped[str] = mapped_column(String(255), nullable=False, index=True)
    operator: Mapped[str] = mapped_column(String(128), nullable=False, index=True)
    address: Mapped[str] = mapped_column(Text, nullable=False)
    city: Mapped[str] = mapped_column(String(100), default="Navi Mumbai", nullable=False, index=True)
    state: Mapped[str] = mapped_column(String(100), default="Maharashtra", nullable=False)
    country: Mapped[str] = mapped_column(String(100), default="India", nullable=False)
    postal_code: Mapped[str | None] = mapped_column(String(20), nullable=True)

    # PostGIS geodetic point (Longitude, Latitude) with SRID 4326
    location = mapped_column(Geography(geometry_type="POINT", srid=4326), nullable=False)

    active: Mapped[bool] = mapped_column(default=True, server_default="true")
    is_verified: Mapped[bool] = mapped_column(Boolean, default=False, nullable=False)
    verification_status: Mapped[str] = mapped_column(
        String(32), default=StationVerificationStatus.COMMUNITY_ADDED.value, nullable=False
    )
    source: Mapped[str] = mapped_column(String(32), default="LEGACY", server_default="LEGACY", nullable=False)
    created_by: Mapped[uuid.UUID | None] = mapped_column(
        UUID(as_uuid=True), ForeignKey("users.id", ondelete="SET NULL"), nullable=True
    )
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), default=lambda: datetime.now(timezone.utc), nullable=False
    )
    updated_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True),
        default=lambda: datetime.now(timezone.utc),
        onupdate=lambda: datetime.now(timezone.utc),
        nullable=False,
    )

    # Relationships
    creator = relationship("User", back_populates="stations_created")
    offered_fuels = relationship("StationFuelType", back_populates="station", cascade="all, delete-orphan")
    reports = relationship("AvailabilityReport", back_populates="station", cascade="all, delete-orphan")
    images = relationship("Image", back_populates="station")
