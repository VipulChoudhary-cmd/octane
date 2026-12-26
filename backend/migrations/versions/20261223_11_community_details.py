"""Immediate photo-backed observations, separate from established offerings."""
from alembic import op
revision = '20261223_11'
down_revision = '20261222_10'
branch_labels = None
depends_on = None

STATEMENTS = ["""CREATE TABLE community_station_details (
 id uuid PRIMARY KEY, user_id uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
 station_id uuid NOT NULL REFERENCES fuel_stations(id) ON DELETE CASCADE,
 image_id uuid NOT NULL UNIQUE REFERENCES images(id) ON DELETE CASCADE,
 fuel_type_id uuid REFERENCES fuel_types(id), connector_code varchar(64),
 output_kw double precision, connector_count integer, fingerprint varchar(64) NOT NULL,
 reported_at timestamptz NOT NULL,
 CONSTRAINT ck_community_kind CHECK ((fuel_type_id IS NOT NULL AND connector_code IS NULL AND output_kw IS NULL AND connector_count IS NULL)
   OR (fuel_type_id IS NULL AND connector_code IS NOT NULL)),
 CONSTRAINT ck_community_power CHECK (output_kw IS NULL OR output_kw>0 AND output_kw<=2000),
 CONSTRAINT ck_community_count CHECK (connector_count IS NULL OR connector_count BETWEEN 1 AND 100))""",
 'CREATE INDEX ix_community_station_latest ON community_station_details(station_id,reported_at DESC)',
 'CREATE INDEX ix_community_user_latest ON community_station_details(user_id,reported_at DESC)',
 'ALTER TABLE community_station_details ENABLE ROW LEVEL SECURITY',
 'REVOKE ALL ON community_station_details FROM PUBLIC',
 """DO $roles$ DECLARE r text; BEGIN
 FOR r IN SELECT rolname FROM pg_roles WHERE rolname IN ('anon','authenticated') LOOP
 EXECUTE format('REVOKE ALL ON community_station_details FROM %I',r); END LOOP;
 IF EXISTS(SELECT 1 FROM pg_roles WHERE rolname='octane_runtime') THEN
 GRANT SELECT,INSERT ON community_station_details TO octane_runtime;
 CREATE POLICY community_backend_read ON community_station_details FOR SELECT TO octane_runtime USING(true);
 CREATE POLICY community_backend_insert ON community_station_details FOR INSERT TO octane_runtime WITH CHECK(true);
 END IF; END $roles$"""]

def upgrade():
    for statement in STATEMENTS: op.execute(statement)

def downgrade():
    raise RuntimeError('Preserve user observations; use a reviewed forward migration')
