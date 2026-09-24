"""Export all SQLAlchemy models for easy discovery and Alembic autogenerate."""

from app.models.user import User
from app.models.fuel_type import FuelType
from app.models.fuel_station import FuelStation
from app.models.station_fuel_type import StationFuelType
from app.models.availability_report import AvailabilityReport
from app.models.availability_report_item import AvailabilityReportItem
from app.models.image import Image

__all__ = [
    "User",
    "FuelType",
    "FuelStation",
    "StationFuelType",
    "AvailabilityReport",
    "AvailabilityReportItem",
    "Image",
]
