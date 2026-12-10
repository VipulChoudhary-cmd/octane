"""Add durable receipts and reversible moderation without replacing contributions."""
from alembic import op
import sqlalchemy as sa
from sqlalchemy.dialects import postgresql as pg

revision = "20261210_04"
down_revision = "20261210_03"
branch_labels = None
depends_on = None


def upgrade():
    for table in ("availability_reports", "images"):
        op.add_column(table, sa.Column("moderation_state", sa.String(16), nullable=False, server_default="VISIBLE"))
        op.add_column(table, sa.Column("moderation_reason", sa.Text()))
        op.add_column(table, sa.Column("moderated_by", pg.UUID(as_uuid=True), sa.ForeignKey("users.id", ondelete="RESTRICT")))
        op.add_column(table, sa.Column("moderated_at", sa.DateTime(timezone=True)))
        op.create_check_constraint(f"ck_{table}_moderation", table, "moderation_state IN ('VISIBLE', 'HIDDEN')")
    op.create_table("contribution_receipts",
        sa.Column("user_id", pg.UUID(), sa.ForeignKey("users.id", ondelete="CASCADE"), primary_key=True),
        sa.Column("operation", sa.String(32), primary_key=True),
        sa.Column("key", pg.UUID(), primary_key=True),
        sa.Column("fingerprint", sa.String(64), nullable=False),
        sa.Column("report_id", pg.UUID(), sa.ForeignKey("availability_reports.id", ondelete="CASCADE")),
        sa.Column("station_id", pg.UUID(), sa.ForeignKey("fuel_stations.id", ondelete="CASCADE")),
        sa.Column("response", pg.JSONB(), nullable=False),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False),
        sa.CheckConstraint("(operation = 'REPORT' AND report_id IS NOT NULL AND station_id IS NULL) OR (operation = 'STATION' AND station_id IS NOT NULL AND report_id IS NULL)", name="ck_receipt_resource"))
    op.create_table("fuel_suggestions",
        sa.Column("id", pg.UUID(), primary_key=True),
        sa.Column("user_id", pg.UUID(), sa.ForeignKey("users.id", ondelete="RESTRICT"), nullable=False),
        sa.Column("station_id", pg.UUID(), sa.ForeignKey("fuel_stations.id", ondelete="RESTRICT"), nullable=False),
        sa.Column("fuel_type_id", pg.UUID(), sa.ForeignKey("fuel_types.id", ondelete="RESTRICT"), nullable=False),
        sa.Column("state", sa.String(16), nullable=False, server_default="PENDING"),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("decided_by", pg.UUID(), sa.ForeignKey("users.id", ondelete="RESTRICT")),
        sa.Column("decided_at", sa.DateTime(timezone=True)), sa.Column("reason", sa.Text()),
        sa.CheckConstraint("state IN ('PENDING', 'APPROVED', 'REJECTED')", name="ck_suggestion_state"))
    op.create_index("uq_pending_fuel_suggestion", "fuel_suggestions", ["station_id", "fuel_type_id"], unique=True, postgresql_where=sa.text("state = 'PENDING'"))
    op.create_table("moderation_audit",
        sa.Column("id", pg.UUID(), primary_key=True),
        sa.Column("administrator_id", pg.UUID(), sa.ForeignKey("users.id", ondelete="RESTRICT")),
        sa.Column("source", sa.String(16), nullable=False), sa.Column("action", sa.String(48), nullable=False),
        sa.Column("target_type", sa.String(32), nullable=False), sa.Column("target_id", pg.UUID(), nullable=False),
        sa.Column("previous_state", pg.JSONB(), nullable=False), sa.Column("new_state", pg.JSONB(), nullable=False),
        sa.Column("reason", sa.Text(), nullable=False), sa.Column("created_at", sa.DateTime(timezone=True), nullable=False),
        sa.CheckConstraint("source IN ('ADMIN_API', 'LOCAL_CLI') AND (source = 'LOCAL_CLI' OR administrator_id IS NOT NULL)", name="ck_audit_actor"))
    op.create_index("ix_moderation_audit_created_at", "moderation_audit", ["created_at"])
    # Eligibility is applied BEFORE ranking, so a hidden/MISMATCH latest report
    # cannot mask an older eligible report. All readers keep using this one view.
    op.execute("""CREATE OR REPLACE VIEW station_current_availability AS
      WITH ranked_reports AS (
        SELECT r.id AS report_id, r.station_id, r.reported_at,
          r.verification_status AS report_verification, i.fuel_type_id, i.status AS fuel_status,
          ROW_NUMBER() OVER (PARTITION BY r.station_id, i.fuel_type_id
            ORDER BY r.reported_at DESC, r.id DESC) AS rn
        FROM availability_reports r JOIN availability_report_items i ON r.id = i.report_id
        WHERE r.moderation_state = 'VISIBLE' AND r.verification_status IN ('VERIFIED', 'POSSIBLE')
      ) SELECT station_id, fuel_type_id, fuel_status, reported_at, report_verification, report_id,
        CASE WHEN reported_at >= NOW() - INTERVAL '30 minutes' THEN 'FRESH'
          WHEN reported_at >= NOW() - INTERVAL '2 hours' THEN 'RECENT'
          WHEN reported_at >= NOW() - INTERVAL '6 hours' THEN 'AGING' ELSE 'STALE' END AS freshness
      FROM ranked_reports WHERE rn = 1""")


def downgrade():
    raise RuntimeError("Contribution/moderation history is forward-only; restore a backup to roll back")
