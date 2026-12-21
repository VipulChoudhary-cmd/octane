"""external_ev_sources

Revision ID: 20261221_08
Revises: 20261215_07
Create Date: 2026-12-21 18:07:38.735830+00:00

"""
from typing import Sequence, Union

from alembic import op


# revision identifiers, used by Alembic.
revision: str = '20261221_08'
down_revision: Union[str, None] = '20261215_07'
branch_labels: Union[str, Sequence[str], None] = None
depends_on: Union[str, Sequence[str], None] = None


def upgrade() -> None:
    op.execute("""ALTER TABLE fuel_stations DROP CONSTRAINT ck_station_source,
        ADD CONSTRAINT ck_station_source CHECK
        (source IN ('LEGACY','SEED','COMMUNITY','OSM','ADMIN','EV_INDIA','OCM'))""")


def downgrade() -> None:
    raise RuntimeError('External source provenance is forward-only; preserve imported stations')
