"""Small durable contribution receipts and private moderation records."""
import uuid
from datetime import datetime, timezone
from sqlalchemy import CheckConstraint, DateTime, ForeignKey, Index, String, Text, text
from sqlalchemy.dialects.postgresql import JSONB, UUID
from sqlalchemy.orm import Mapped, mapped_column
from app.db.base import Base


class ContributionReceipt(Base):
    __tablename__ = "contribution_receipts"
    user_id: Mapped[uuid.UUID] = mapped_column(UUID(as_uuid=True), ForeignKey("users.id", ondelete="CASCADE"), primary_key=True)
    operation: Mapped[str] = mapped_column(String(32), primary_key=True)
    key: Mapped[uuid.UUID] = mapped_column(UUID(as_uuid=True), primary_key=True)
    fingerprint: Mapped[str] = mapped_column(String(64), nullable=False)
    report_id: Mapped[uuid.UUID | None] = mapped_column(UUID(as_uuid=True), ForeignKey("availability_reports.id", ondelete="CASCADE"))
    station_id: Mapped[uuid.UUID | None] = mapped_column(UUID(as_uuid=True), ForeignKey("fuel_stations.id", ondelete="CASCADE"))
    response: Mapped[dict] = mapped_column(JSONB, nullable=False)
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=lambda: datetime.now(timezone.utc))
    __table_args__ = (CheckConstraint("(operation IN ('REPORT','CONFIRM') AND report_id IS NOT NULL AND station_id IS NULL) OR (operation IN ('STATION','BATCH','ADMIN_UPDATE','ADMIN_CONFIRM','ADMIN_CREATE') AND station_id IS NOT NULL AND report_id IS NULL)", name="ck_receipt_resource"),)


class FuelSuggestion(Base):
    __tablename__ = "fuel_suggestions"
    id: Mapped[uuid.UUID] = mapped_column(UUID(as_uuid=True), primary_key=True, default=uuid.uuid4)
    user_id: Mapped[uuid.UUID] = mapped_column(UUID(as_uuid=True), ForeignKey("users.id", ondelete="RESTRICT"))
    station_id: Mapped[uuid.UUID] = mapped_column(UUID(as_uuid=True), ForeignKey("fuel_stations.id", ondelete="RESTRICT"))
    fuel_type_id: Mapped[uuid.UUID] = mapped_column(UUID(as_uuid=True), ForeignKey("fuel_types.id", ondelete="RESTRICT"))
    state: Mapped[str] = mapped_column(String(16), default="PENDING", server_default="PENDING")
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=lambda: datetime.now(timezone.utc))
    decided_by: Mapped[uuid.UUID | None] = mapped_column(UUID(as_uuid=True), ForeignKey("users.id", ondelete="RESTRICT"))
    decided_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))
    reason: Mapped[str | None] = mapped_column(Text)
    __table_args__ = (
        CheckConstraint("state IN ('PENDING', 'APPROVED', 'REJECTED')", name="ck_suggestion_state"),
        Index("uq_pending_fuel_suggestion", "station_id", "fuel_type_id", unique=True, postgresql_where=text("state = 'PENDING'")),
    )


class ModerationAudit(Base):
    __tablename__ = "moderation_audit"
    id: Mapped[uuid.UUID] = mapped_column(UUID(as_uuid=True), primary_key=True, default=uuid.uuid4)
    administrator_id: Mapped[uuid.UUID | None] = mapped_column(UUID(as_uuid=True), ForeignKey("users.id", ondelete="RESTRICT"))
    source: Mapped[str] = mapped_column(String(16), default="ADMIN_API")
    action: Mapped[str] = mapped_column(String(48))
    target_type: Mapped[str] = mapped_column(String(32))
    target_id: Mapped[uuid.UUID] = mapped_column(UUID(as_uuid=True))
    previous_state: Mapped[dict] = mapped_column(JSONB)
    new_state: Mapped[dict] = mapped_column(JSONB)
    reason: Mapped[str] = mapped_column(Text)
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=lambda: datetime.now(timezone.utc), index=True)


class Confirmation(Base):
    __tablename__ = "report_confirmations"
    report_id: Mapped[uuid.UUID] = mapped_column(ForeignKey("availability_reports.id", ondelete="CASCADE"), primary_key=True)
    user_id: Mapped[uuid.UUID] = mapped_column(ForeignKey("users.id", ondelete="CASCADE"), primary_key=True)
    fuel_type_id: Mapped[uuid.UUID] = mapped_column(ForeignKey("fuel_types.id"), primary_key=True)
    station_id: Mapped[uuid.UUID] = mapped_column(ForeignKey("fuel_stations.id"))
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), server_default=text("now()"))
    accuracy: Mapped[float]
    distance: Mapped[float]
    verification: Mapped[str] = mapped_column(String(32))
