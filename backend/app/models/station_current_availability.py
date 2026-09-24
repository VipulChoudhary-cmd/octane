"""View model for station current availability."""

import uuid
from datetime import datetime
from sqlalchemy import Column, String, DateTime, Enum, text
from sqlalchemy.dialects.postgresql import UUID
from app.db.base import Base

class StationCurrentAvailabilityView(Base):
    __tablename__ = "station_current_availability"
    __table_args__ = {"info": dict(is_view=True)}

    station_id = Column(UUID(as_uuid=True), primary_key=True)
    fuel_type_id = Column(UUID(as_uuid=True), primary_key=True)
    fuel_status = Column(String(32))
    reported_at = Column(DateTime(timezone=True))
    report_verification = Column(String(32))
    report_id = Column(UUID(as_uuid=True))
    freshness = Column(String(32))
