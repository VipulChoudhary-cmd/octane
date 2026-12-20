"""Approximate operational windows, not municipal or registration boundaries.

Coordinates use south, west, north, east order. The regional window covers
Airoli–Belapur and the Kharghar/Taloja–Panvel/Ulwe corridor, including fringes.
"""

NAVI_MUMBAI_BOUNDS = (18.93, 72.97, 19.19, 73.18)
NAVI_MUMBAI_LATITUDE = 19.06
NAVI_MUMBAI_LONGITUDE = 73.065
MAHARASHTRA_BOUNDS = (15.60, 72.60, 22.10, 80.95)
MAHARASHTRA_LATITUDE = 19.05
MAHARASHTRA_LONGITUDE = 76.75

OSM_AREAS = {
    "maharashtra": MAHARASHTRA_BOUNDS,
    "navi-mumbai": NAVI_MUMBAI_BOUNDS,
    "airoli": (19.135, 72.975, 19.19, 73.035),
    "ghansoli": (19.105, 72.975, 19.145, 73.04),
    "kopar-khairane": (19.085, 72.98, 19.12, 73.04),
    "vashi": (19.065, 72.97, 19.095, 73.025),
    "turbhe": (19.065, 73.005, 19.10, 73.045),
    "sanpada": (19.055, 73.002, 19.0685, 73.018),
    "juinagar": (19.04, 73.005, 19.065, 73.035),
    "nerul": (19.015, 72.995, 19.055, 73.035),
    "seawoods": (19.009, 73.007, 19.027, 73.029),
    "belapur": (18.995, 73.025, 19.045, 73.065),
    "kharghar": (19.015, 73.045, 19.085, 73.095),
    "kamothe": (19.005, 73.075, 19.035, 73.115),
    "kalamboli": (19.02, 73.08, 19.055, 73.135),
    "taloja": (19.045, 73.075, 19.12, 73.18),
    "ulwe": (18.94, 73.00, 19.01, 73.065),
    "panvel": (18.93, 73.065, 19.045, 73.18),
}
