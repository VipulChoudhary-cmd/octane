"""Keep the original report attachment as a non-reusable tombstone."""
from alembic import op

revision = "20261212_05"
down_revision = "20261210_04"


def upgrade():
    op.execute("""
        ALTER TABLE images
          ADD COLUMN deletion_requested_at timestamptz,
          ADD COLUMN deletion_requested_by uuid REFERENCES users(id) ON DELETE RESTRICT,
          ADD COLUMN deletion_reason text,
          ADD COLUMN deleted_at timestamptz,
          ADD CONSTRAINT ck_deletion CHECK (
            (deletion_requested_at IS NULL AND deleted_at IS NULL
              AND deletion_requested_by IS NULL AND deletion_reason IS NULL)
            OR (deletion_requested_at IS NOT NULL AND moderation_state='HIDDEN'
              AND deletion_requested_by IS NOT NULL AND deletion_reason IS NOT NULL
              AND length(trim(deletion_reason)) BETWEEN 5 AND 1000))
    """)
    op.create_index("uq_evidence_object", "images", ["storage_bucket", "storage_path"], unique=True)


def downgrade():
    raise RuntimeError("Deletion history must survive rollback. Restore a reviewed backup.")
