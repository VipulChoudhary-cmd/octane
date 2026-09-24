"""Core constants, enums, and default thresholds for Octane."""

from enum import Enum


class UserRole(str, Enum):
    USER = "USER"
    MODERATOR = "MODERATOR"
    ADMIN = "ADMIN"


class FuelCategory(str, Enum):
    """Broad categories for fuels, with ELECTRIC kept explicitly distinct from liquid fuels."""
    CONVENTIONAL = "CONVENTIONAL"  # Petrol, Diesel
    GAS = "GAS"                    # CNG, LPG, Hydrogen
    ELECTRIC = "ELECTRIC"          # EV Fast DC, Destination AC
    PREMIUM_PETROL = "PREMIUM_PETROL" # High Octane products
    ALTERNATIVE = "ALTERNATIVE"    # Biofuels, Ethanol blends, etc.


class AvailabilityStatus(str, Enum):
    AVAILABLE = "AVAILABLE"
    UNAVAILABLE = "UNAVAILABLE"
    LIMITED = "LIMITED"
    UNKNOWN = "UNKNOWN"


class VerificationStatus(str, Enum):
    VERIFIED = "VERIFIED"
    POSSIBLE = "POSSIBLE"
    MISMATCH = "MISMATCH"


class StationVerificationStatus(str, Enum):
    OFFICIAL = "OFFICIAL"
    VERIFIED = "VERIFIED"
    COMMUNITY_ADDED = "COMMUNITY_ADDED"
    SUSPICIOUS = "SUSPICIOUS"


# Default geographic threshold values in meters
# These can be overridden dynamically by environment variables in Settings
DEFAULT_VERIFIED_DISTANCE_M: float = 50.0
DEFAULT_POSSIBLE_DISTANCE_M: float = 150.0
DEFAULT_DUPLICATE_WARNING_DISTANCE_M: float = 50.0
DEFAULT_MAX_ACCEPTABLE_GPS_ACCURACY_M: float = 35.0
DEFAULT_SEARCH_RADIUS_M: float = 5000.0

# Initial geographic anchor (Nerul, Navi Mumbai, India)
NERUL_LATITUDE: float = 19.0330
NERUL_LONGITUDE: float = 73.0160
