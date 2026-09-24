"""Database-driven normalized Fuel Type catalog model."""

import uuid
from datetime import datetime, timezone
from typing import Any, Dict
from sqlalchemy import Boolean, DateTime, Integer, String, Text
from sqlalchemy.dialects.postgresql import JSONB, UUID
from sqlalchemy.orm import Mapped, mapped_column, relationship
from app.db.base import Base
from app.core.constants import FuelCategory


class FuelType(Base):
    """
    Normalized fuel products catalog.
    Neither fuel names (XP95, XP100, Speed97, etc.) nor categories are hardcoded in application logic.
    EV Charging is modeled in a distinct 'ELECTRIC' category with extensible JSONB metadata.
    """
    __tablename__ = "fuel_types"

    id: Mapped[uuid.UUID] = mapped_column(UUID(as_uuid=True), primary_key=True, default=uuid.uuid4)
    code: Mapped[str] = mapped_column(String(32), unique=True, nullable=False, index=True)
    name: Mapped[str] = mapped_column(String(64), nullable=False)
    category: Mapped[str] = mapped_column(
        String(32), default=FuelCategory.CONVENTIONAL.value, nullable=False, index=True
    )
    description: Mapped[str | None] = mapped_column(Text, nullable=True)
    is_active: Mapped[bool] = mapped_column(Boolean, default=True, nullable=False)
    display_order: Mapped[int] = mapped_column(Integer, default=0, nullable=False)
    # Extensible JSON metadata: e.g. for ELECTRIC: {"connector_types": ["CCS2"], "max_kw": 60}
    metadata_: Mapped[Dict[str, Any]] = mapped_column("metadata", JSONB, default=dict, nullable=False)
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), default=lambda: datetime.now(timezone.utc), nullable=False
    )

    # Relationships
    stations = relationship("StationFuelType", back_populates="fuel_type")
    report_items = relationship("AvailabilityReportItem", back_populates="fuel_type")
