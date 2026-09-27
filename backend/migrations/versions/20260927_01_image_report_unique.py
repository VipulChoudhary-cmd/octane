"""Allow at most one attached evidence image per availability report."""

from alembic import op


revision = "20260927_01"
down_revision = None
branch_labels = None
depends_on = None


def upgrade() -> None:
    # Fresh databases get this index from the initialization SQL; existing DBs
    # receive it from this migration. IF NOT EXISTS supports both paths.
    op.execute(
        "CREATE UNIQUE INDEX IF NOT EXISTS uq_images_report_id_not_null "
        "ON images (report_id) WHERE report_id IS NOT NULL"
    )


def downgrade() -> None:
    op.execute("DROP INDEX IF EXISTS uq_images_report_id_not_null")
