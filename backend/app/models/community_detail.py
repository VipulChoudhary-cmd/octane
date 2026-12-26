import uuid
from datetime import datetime
from sqlalchemy import DateTime, ForeignKey, String, Float, Integer, Index
from sqlalchemy.dialects.postgresql import UUID
from sqlalchemy.orm import Mapped, mapped_column
from app.db.base import Base


class CommunityDetail(Base):
    __tablename__ = 'community_station_details'
    id: Mapped[uuid.UUID] = mapped_column(UUID(as_uuid=True), primary_key=True)
    user_id: Mapped[uuid.UUID] = mapped_column(ForeignKey('users.id', ondelete='CASCADE'))
    station_id: Mapped[uuid.UUID] = mapped_column(ForeignKey('fuel_stations.id', ondelete='CASCADE'))
    image_id: Mapped[uuid.UUID] = mapped_column(ForeignKey('images.id', ondelete='CASCADE'), unique=True)
    fuel_type_id: Mapped[uuid.UUID | None] = mapped_column(ForeignKey('fuel_types.id'))
    connector_code: Mapped[str | None] = mapped_column(String(64))
    output_kw: Mapped[float | None] = mapped_column(Float)
    connector_count: Mapped[int | None] = mapped_column(Integer)
    fingerprint: Mapped[str] = mapped_column(String(64))
    reported_at: Mapped[datetime] = mapped_column(DateTime(timezone=True))
    __table_args__ = (Index('ix_community_station_latest','station_id','reported_at'),
        Index('ix_community_user_latest','user_id','reported_at'))
