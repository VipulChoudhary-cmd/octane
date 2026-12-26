"""Export all SQLAlchemy models for easy discovery and Alembic autogenerate."""

from app.models.user import User
from app.models.fuel_type import FuelType
from app.models.fuel_station import FuelStation
from app.models.station_fuel_type import StationFuelType
from app.models.availability_report import AvailabilityReport
from app.models.availability_report_item import AvailabilityReportItem
from app.models.image import Image
from app.models.osm_station_source import OsmStationSource

__all__ = [
    "User",
    "FuelType",
    "FuelStation",
    "StationFuelType",
    "AvailabilityReport",
    "AvailabilityReportItem",
    "Image",
    "OsmStationSource",
    "CrowdReport",
]
from app.models.reliability import ContributionReceipt, FuelSuggestion, ModerationAudit
from app.models.crowd_report import CrowdReport
from app.models.community_detail import CommunityDetail
