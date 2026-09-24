"""Association model linking FuelStations and FuelTypes."""

import uuid
from datetime import datetime, timezone
from sqlalchemy import Boolean, DateTime, ForeignKey
from sqlalchemy.dialects.postgresql import UUID
from sqlalchemy.orm import Mapped, mapped_column, relationship
from app.db.base import Base


class StationFuelType(Base):
    """Represents which fuel products a physical station offers."""
    __tablename__ = "station_fuel_types"

    station_id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True), ForeignKey("fuel_stations.id", ondelete="CASCADE"), primary_key=True
    )
    fuel_type_id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True), ForeignKey("fuel_types.id", ondelete="CASCADE"), primary_key=True
    )
    is_available_product: Mapped[bool] = mapped_column(Boolean, default=True, nullable=False)
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), default=lambda: datetime.now(timezone.utc), nullable=False
    )

    # Relationships
    station = relationship("FuelStation", back_populates="offered_fuels")
    fuel_type = relationship("FuelType", back_populates="stations")
