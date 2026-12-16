"""Explicitly distinguish remote administrative reports from community fixes."""
from alembic import op

revision = "20261215_07"
down_revision = "20261215_06"


def upgrade():
    op.execute("ALTER TABLE users ADD COLUMN suspended boolean NOT NULL DEFAULT false")
    op.execute("""ALTER TABLE fuel_stations ADD COLUMN active boolean NOT NULL DEFAULT true,
        DROP CONSTRAINT ck_station_source,
        ADD CONSTRAINT ck_station_source CHECK (source IN ('LEGACY','SEED','COMMUNITY','OSM','ADMIN'))""")
    op.execute("""ALTER TABLE availability_reports
        ALTER COLUMN report_location DROP NOT NULL,
        ALTER COLUMN gps_accuracy_meters DROP NOT NULL,
        ALTER COLUMN verification_distance_meters DROP NOT NULL,
        DROP CONSTRAINT availability_reports_verification_status_check,
        ADD CONSTRAINT ck_origin CHECK (
          (verification_status = 'ADMIN' AND report_location IS NULL AND gps_accuracy_meters IS NULL AND verification_distance_meters IS NULL)
          OR (verification_status IN ('VERIFIED','POSSIBLE','MISMATCH','ADMIN') AND report_location IS NOT NULL
              AND gps_accuracy_meters IS NOT NULL AND verification_distance_meters IS NOT NULL))""")
    op.execute("""ALTER TABLE images ALTER COLUMN capture_location DROP NOT NULL,
        ALTER COLUMN gps_accuracy_meters DROP NOT NULL,
        ADD CONSTRAINT ck_image_location_pair CHECK ((capture_location IS NULL) = (gps_accuracy_meters IS NULL))""")
    op.execute("""ALTER TABLE contribution_receipts DROP CONSTRAINT ck_receipt_resource,
        ADD CONSTRAINT ck_receipt_resource CHECK (
        (operation IN ('REPORT','CONFIRM') AND report_id IS NOT NULL AND station_id IS NULL)
        OR (operation IN ('STATION','BATCH','ADMIN_UPDATE','ADMIN_CONFIRM','ADMIN_CREATE') AND station_id IS NOT NULL AND report_id IS NULL))""")
    op.execute("""CREATE OR REPLACE VIEW station_current_availability AS
      WITH ranked_reports AS (
        SELECT r.id AS report_id, r.station_id, r.reported_at,
          r.verification_status AS report_verification, i.fuel_type_id, i.status AS fuel_status,
          ROW_NUMBER() OVER (PARTITION BY r.station_id, i.fuel_type_id
            ORDER BY r.reported_at DESC, r.id DESC) AS rn
        FROM availability_reports r JOIN availability_report_items i ON r.id = i.report_id
        WHERE r.moderation_state = 'VISIBLE' AND r.verification_status IN ('VERIFIED', 'POSSIBLE', 'ADMIN')
      ) SELECT station_id, fuel_type_id, fuel_status, reported_at, report_verification, report_id,
        CASE WHEN reported_at >= NOW() - INTERVAL '30 minutes' THEN 'FRESH'
          WHEN reported_at >= NOW() - INTERVAL '2 hours' THEN 'RECENT'
          WHEN reported_at >= NOW() - INTERVAL '6 hours' THEN 'AGING' ELSE 'STALE' END AS freshness
      FROM ranked_reports WHERE rn = 1""")


def downgrade():
    raise RuntimeError("Preserve administrative history. Restore the pre-upgrade snapshot.")
