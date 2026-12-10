"""Track station provenance without changing verification or relationships."""

from alembic import op

revision = "20261210_02"
down_revision = "20261210_01"
branch_labels = None
depends_on = None


def upgrade() -> None:
    # IF NOT EXISTS also supports the repository's fresh bootstrap SQL workflow.
    op.execute("ALTER TABLE fuel_stations ADD COLUMN IF NOT EXISTS source VARCHAR(32) NOT NULL DEFAULT 'LEGACY'")
    op.execute("""ALTER TABLE fuel_stations ADD CONSTRAINT ck_station_source
        CHECK (source IN ('LEGACY', 'SEED', 'COMMUNITY', 'OSM'))""")
    # Only the four known bootstrap UUIDs, never arbitrary stations, are seeds.
    op.execute("""UPDATE fuel_stations SET source = 'SEED'
        WHERE source = 'LEGACY' AND created_by IS NULL AND id IN (
        '10000000-0000-0000-0000-000000000001',
        '10000000-0000-0000-0000-000000000002',
        '10000000-0000-0000-0000-000000000003',
        '10000000-0000-0000-0000-000000000004')""")


def downgrade() -> None:
    raise RuntimeError("Station provenance is forward-only; restore a backup to roll back")
