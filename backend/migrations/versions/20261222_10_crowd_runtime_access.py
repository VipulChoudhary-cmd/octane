"""Permit only the existing trusted backend role to use crowd observations."""
from alembic import op

revision = '20261222_10'
down_revision = '20261221_09'
branch_labels = None
depends_on = None


def upgrade():
    op.execute("""DO $backend$ BEGIN
      IF EXISTS(SELECT 1 FROM pg_roles WHERE rolname='octane_runtime') THEN
        GRANT SELECT, INSERT, UPDATE ON crowd_reports TO octane_runtime;
        CREATE POLICY crowd_backend_read ON crowd_reports FOR SELECT TO octane_runtime USING (true);
        CREATE POLICY crowd_backend_insert ON crowd_reports FOR INSERT TO octane_runtime WITH CHECK (true);
        CREATE POLICY crowd_backend_update ON crowd_reports FOR UPDATE TO octane_runtime USING (true) WITH CHECK (true);
      END IF;
    END $backend$""")


def downgrade():
    raise RuntimeError('Review backend access before a forward-only permissions change')
