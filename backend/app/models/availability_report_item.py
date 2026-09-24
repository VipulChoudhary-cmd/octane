"""Availability Report Item model for individual fuel observations."""

import uuid
from datetime import datetime, timezone
from sqlalchemy import DateTime, ForeignKey, String, UniqueConstraint
from sqlalchemy.dialects.postgresql import UUID
from sqlalchemy.orm import Mapped, mapped_column, relationship
from app.db.base import Base
from app.core.constants import AvailabilityStatus


class AvailabilityReportItem(Base):
    __tablename__ = "availability_report_items"
    __table_args__ = (
        UniqueConstraint("report_id", "fuel_type_id", name="uq_report_fuel_type"),
    )

    id: Mapped[uuid.UUID] = mapped_column(UUID(as_uuid=True), primary_key=True, default=uuid.uuid4)
    report_id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True), ForeignKey("availability_reports.id", ondelete="CASCADE"), nullable=False, index=True
    )
    fuel_type_id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True), ForeignKey("fuel_types.id", ondelete="RESTRICT"), nullable=False, index=True
    )
    status: Mapped[str] = mapped_column(
        String(32), default=AvailabilityStatus.AVAILABLE.value, nullable=False
    )
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), default=lambda: datetime.now(timezone.utc), nullable=False
    )

    # Relationships
    report = relationship("AvailabilityReport", back_populates="items")
    fuel_type = relationship("FuelType", back_populates="report_items")
