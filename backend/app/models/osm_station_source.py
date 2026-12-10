"""Administrative OSM provenance; never part of the public station schema."""
import uuid
from datetime import datetime

from sqlalchemy import BigInteger, CheckConstraint, DateTime, ForeignKey, Integer, String
from sqlalchemy.dialects.postgresql import JSONB, UUID
from sqlalchemy.orm import Mapped, mapped_column

from app.db.base import Base


class OsmStationSource(Base):
    __tablename__ = "osm_station_sources"
    __table_args__ = (
        CheckConstraint("element_type IN ('node', 'way', 'relation')", name="ck_osm_element_type"),
        CheckConstraint("element_id > 0", name="ck_osm_element_id"),
        CheckConstraint("version IS NULL OR version > 0", name="ck_osm_version"),
    )

    element_type: Mapped[str] = mapped_column(String(8), primary_key=True)
    element_id: Mapped[int] = mapped_column(BigInteger, primary_key=True)
    station_id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True), ForeignKey("fuel_stations.id", ondelete="RESTRICT"), nullable=False, index=True,
    )
    version: Mapped[int | None] = mapped_column(Integer)
    modified_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))
    imported_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), nullable=False)
    # Selected station tags only: excludes OSM editor identities and unrelated tags.
    tags: Mapped[dict] = mapped_column(JSONB, nullable=False)
