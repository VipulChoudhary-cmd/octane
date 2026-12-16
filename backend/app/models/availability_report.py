"""Availability Report model for historical crowdsourced reports."""

import uuid
from datetime import datetime, timezone
from geoalchemy2 import Geography
from sqlalchemy import DateTime, Float, ForeignKey, String, Text
from sqlalchemy.dialects.postgresql import UUID
from sqlalchemy.orm import Mapped, mapped_column, relationship
from app.db.base import Base
from app.core.constants import VerificationStatus


class AvailabilityReport(Base):
    __tablename__ = "availability_reports"

    id: Mapped[uuid.UUID] = mapped_column(UUID(as_uuid=True), primary_key=True, default=uuid.uuid4)
    station_id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True), ForeignKey("fuel_stations.id", ondelete="CASCADE"), nullable=False, index=True
    )
    user_id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True), ForeignKey("users.id", ondelete="CASCADE"), nullable=False, index=True
    )
    reported_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), default=lambda: datetime.now(timezone.utc), nullable=False, index=True
    )

    # PostGIS report capture location
    report_location = mapped_column(Geography(geometry_type="POINT", srid=4326), nullable=True)
    gps_accuracy_meters: Mapped[float | None] = mapped_column(Float, nullable=True)

    notes: Mapped[str | None] = mapped_column(Text, nullable=True)
    moderation_state: Mapped[str] = mapped_column(String(16), default="VISIBLE", server_default="VISIBLE", nullable=False)
    moderation_reason: Mapped[str | None] = mapped_column(Text)
    moderated_by: Mapped[uuid.UUID | None] = mapped_column(UUID(as_uuid=True), ForeignKey("users.id", ondelete="RESTRICT"))
    moderated_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))
    verification_status: Mapped[str] = mapped_column(
        String(32), default=VerificationStatus.POSSIBLE.value, nullable=False
    )
    verification_distance_meters: Mapped[float | None] = mapped_column(Float, nullable=True)

    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), default=lambda: datetime.now(timezone.utc), nullable=False
    )

    # Relationships
    station = relationship("FuelStation", back_populates="reports")
    user = relationship("User", back_populates="reports", foreign_keys=[user_id])
    items = relationship("AvailabilityReportItem", back_populates="report", cascade="all, delete-orphan")
    images = relationship("Image", back_populates="report")
