"""Add OSM external identities without rewriting any existing station data."""
from alembic import op
import sqlalchemy as sa
from sqlalchemy.dialects import postgresql

revision = "20261210_03"
down_revision = "20261210_02"
branch_labels = None
depends_on = None


def upgrade():
    op.create_table(
        "osm_station_sources",
        sa.Column("element_type", sa.String(8), primary_key=True),
        sa.Column("element_id", sa.BigInteger(), primary_key=True),
        sa.Column("station_id", postgresql.UUID(as_uuid=True), sa.ForeignKey("fuel_stations.id", ondelete="RESTRICT"), nullable=False),
        sa.Column("version", sa.Integer()),
        sa.Column("modified_at", sa.DateTime(timezone=True)),
        sa.Column("imported_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("tags", postgresql.JSONB(), nullable=False),
        sa.CheckConstraint("element_type IN ('node', 'way', 'relation')", name="ck_osm_element_type"),
        sa.CheckConstraint("element_id > 0", name="ck_osm_element_id"),
        sa.CheckConstraint("version IS NULL OR version > 0", name="ck_osm_version"),
    )
    op.create_index("ix_osm_station_sources_station_id", "osm_station_sources", ["station_id"])


def downgrade():
    raise RuntimeError("OSM provenance is forward-only; restore a backup to roll back")
