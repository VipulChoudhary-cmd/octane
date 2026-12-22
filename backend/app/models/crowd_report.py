"""One current crowd observation per account and station; no GPS is retained."""
import uuid
from datetime import datetime
from sqlalchemy import CheckConstraint, DateTime, ForeignKey, Index, String
from sqlalchemy.dialects.postgresql import UUID
from sqlalchemy.orm import Mapped, mapped_column
from app.db.base import Base


class CrowdReport(Base):
    __tablename__ = 'crowd_reports'
    station_id: Mapped[uuid.UUID] = mapped_column(UUID(as_uuid=True), ForeignKey('fuel_stations.id', ondelete='CASCADE'), primary_key=True)
    user_id: Mapped[uuid.UUID] = mapped_column(UUID(as_uuid=True), ForeignKey('users.id', ondelete='CASCADE'), primary_key=True)
    submission_id: Mapped[uuid.UUID] = mapped_column(UUID(as_uuid=True), nullable=False)
    level: Mapped[str] = mapped_column(String(16), nullable=False)
    reported_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), nullable=False)
    __table_args__ = (
        CheckConstraint("level IN ('LOW','MODERATE','BUSY')", name='ck_crowd_level'),
        Index('ix_crowd_station_latest', 'station_id', 'reported_at'),
        Index('ix_crowd_user_latest', 'user_id', 'reported_at'),
    )
