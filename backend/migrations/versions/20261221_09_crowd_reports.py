"""One bounded crowd observation per account/station, protected by backend auth."""
from alembic import op

revision = '20261221_09'
down_revision = '20261221_08'
branch_labels = None
depends_on = None


def upgrade():
    for statement in ["""CREATE TABLE crowd_reports (
        station_id uuid NOT NULL REFERENCES fuel_stations(id) ON DELETE CASCADE,
        user_id uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
        submission_id uuid NOT NULL,
        level varchar(16) NOT NULL CONSTRAINT ck_crowd_level CHECK(level IN ('LOW','MODERATE','BUSY')),
        reported_at timestamptz NOT NULL,
        PRIMARY KEY(station_id,user_id))""",
        'CREATE INDEX ix_crowd_station_latest ON crowd_reports(station_id,reported_at DESC)',
        'CREATE INDEX ix_crowd_user_latest ON crowd_reports(user_id,reported_at DESC)',
        'ALTER TABLE crowd_reports ENABLE ROW LEVEL SECURITY',
        'REVOKE ALL ON crowd_reports FROM PUBLIC',
        """DO $roles$ DECLARE role_name text; BEGIN
          FOR role_name IN SELECT rolname FROM pg_roles WHERE rolname IN ('anon','authenticated') LOOP
            EXECUTE format('REVOKE ALL ON crowd_reports FROM %I',role_name);
          END LOOP;
        END $roles$"""]:
        op.execute(statement)


def downgrade():
    raise RuntimeError('Preserve crowd observations; use a reviewed forward migration')
