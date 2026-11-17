"""Numerical analysis with NumPy.

NumPy works on whole arrays at once, so the distance from one incident to
every unit, or the statistics of hundreds of response times, is a single
vectorised calculation instead of a Python loop.
"""

import numpy as np

from core.geo import EARTH_RADIUS_M
from core.models import Incident, parse_iso


def distances_m(lat: float, lng: float, lats, lngs) -> np.ndarray:
    """Haversine distance in metres from one point to many points."""
    lat1 = np.radians(lat)
    lat2 = np.radians(np.asarray(lats, dtype=float))
    d_lat = lat2 - lat1
    d_lng = np.radians(np.asarray(lngs, dtype=float) - lng)
    a = np.sin(d_lat / 2) ** 2 + np.cos(lat1) * np.cos(lat2) * np.sin(d_lng / 2) ** 2
    return 2 * EARTH_RADIUS_M * np.arcsin(np.sqrt(a))


def rank_by_distance(lat: float, lng: float, points: list[tuple[float, float]],
                     limit: int | None = None, max_m: float | None = None) -> list[tuple[int, float]]:
    """Return (index, metres) pairs, nearest first, optionally capped by count or radius."""
    if not points:
        return []
    coords = np.asarray(points, dtype=float)
    dist = distances_m(lat, lng, coords[:, 0], coords[:, 1])
    order = np.argsort(dist, kind="stable")
    if max_m is not None:
        order = order[dist[order] <= max_m]
    if limit is not None:
        order = order[:limit]
    return [(int(i), float(dist[i])) for i in order]


def summary_stats(values) -> dict:
    """Count, mean, median, min, max, standard deviation and 90th percentile."""
    data = np.asarray([v for v in values if v is not None], dtype=float)
    if data.size == 0:
        return {"count": 0, "mean": None, "median": None, "min": None, "max": None, "std": None, "p90": None}
    return {
        "count": int(data.size),
        "mean": round(float(np.mean(data)), 2),
        "median": round(float(np.median(data)), 2),
        "min": round(float(np.min(data)), 2),
        "max": round(float(np.max(data)), 2),
        "std": round(float(np.std(data)), 2),
        "p90": round(float(np.percentile(data, 90)), 2),
    }


def breakdown(labels: list[str]) -> dict[str, dict]:
    """Count and percentage for each distinct label, largest first."""
    if not labels:
        return {}
    names, counts = np.unique(np.asarray(labels), return_counts=True)
    percents = counts / counts.sum() * 100
    order = np.argsort(-counts, kind="stable")
    return {str(names[i]): {"count": int(counts[i]), "percent": round(float(percents[i]), 1)} for i in order}


def _minutes_between(start: str | None, end: str | None) -> float | None:
    if not start or not end:
        return None
    return (parse_iso(end) - parse_iso(start)).total_seconds() / 60


def response_times(incidents: list[Incident]) -> dict[str, dict]:
    """Statistics (in minutes) for each stage of the response."""
    return {
        "report_to_verify": summary_stats([_minutes_between(i.created_at, i.verified_at) for i in incidents]),
        "verify_to_dispatch": summary_stats([_minutes_between(i.verified_at, i.dispatched_at) for i in incidents]),
        "dispatch_to_resolve": summary_stats([_minutes_between(i.dispatched_at, i.resolved_at) for i in incidents]),
        "report_to_resolve": summary_stats([_minutes_between(i.created_at, i.resolved_at) for i in incidents]),
    }
