"""Small geography helpers in plain Python (the NumPy versions live in analytics)."""

import math

from core.constants import GRID_CELL_DEG

EARTH_RADIUS_M = 6_371_000.0
METRES_PER_DEG_LAT = 111_320.0


def haversine_m(lat1: float, lng1: float, lat2: float, lng2: float) -> float:
    """Great-circle distance between two points, in metres."""
    phi1, phi2 = math.radians(lat1), math.radians(lat2)
    d_phi = phi2 - phi1
    d_lambda = math.radians(lng2 - lng1)
    a = math.sin(d_phi / 2) ** 2 + math.cos(phi1) * math.cos(phi2) * math.sin(d_lambda / 2) ** 2
    return 2 * EARTH_RADIUS_M * math.asin(math.sqrt(a))


def in_bbox(lat: float, lng: float, bbox: tuple) -> bool:
    """True if the point lies inside (min_lat, min_lng, max_lat, max_lng)."""
    min_lat, min_lng, max_lat, max_lng = bbox
    return min_lat <= lat <= max_lat and min_lng <= lng <= max_lng


def grid_cell(lat: float, lng: float, size: float = GRID_CELL_DEG) -> str:
    """Name of the grid square that contains the point, e.g. '2378:9041'."""
    return f"{math.floor(lat / size)}:{math.floor(lng / size)}"


def cells_around(lat: float, lng: float, radius_m: float, size: float = GRID_CELL_DEG) -> list[str]:
    """All grid squares that a circle of ``radius_m`` around the point can touch."""
    d_lat = radius_m / METRES_PER_DEG_LAT
    d_lng = radius_m / (METRES_PER_DEG_LAT * max(math.cos(math.radians(lat)), 1e-6))
    row_lo, row_hi = math.floor((lat - d_lat) / size), math.floor((lat + d_lat) / size)
    col_lo, col_hi = math.floor((lng - d_lng) / size), math.floor((lng + d_lng) / size)
    cells = []
    for row in range(row_lo, row_hi + 1):
        for col in range(col_lo, col_hi + 1):
            cells.append(f"{row}:{col}")
    return cells
