"""Community confirmations and additional receipt scopes."""
from alembic import op

revision = "20261215_06"
down_revision = "20261212_05"


def upgrade():
    op.execute("""
        CREATE TABLE report_confirmations (
            report_id uuid REFERENCES availability_reports(id) ON DELETE CASCADE,
            user_id uuid REFERENCES users(id) ON DELETE CASCADE,
            fuel_type_id uuid REFERENCES fuel_types(id),
            station_id uuid NOT NULL REFERENCES fuel_stations(id),
            created_at timestamptz NOT NULL DEFAULT now(),
            accuracy double precision NOT NULL, distance double precision NOT NULL,
            verification varchar(32) NOT NULL,
            PRIMARY KEY(report_id,user_id,fuel_type_id))
    """)
    op.execute("""ALTER TABLE contribution_receipts DROP CONSTRAINT ck_receipt_resource,
        ADD CONSTRAINT ck_receipt_resource CHECK (
        (operation IN ('REPORT','CONFIRM') AND report_id IS NOT NULL AND station_id IS NULL)
        OR (operation IN ('STATION','BATCH') AND station_id IS NOT NULL AND report_id IS NULL))""")


def downgrade():
    raise RuntimeError("Preserve confirmation and receipt data. Restore the pre-upgrade backup if required.")
