"""Dhaka road network in memory. Edges are one-way, so a two-way road is two
edges. A grid index makes finding the nearest road fast."""

import gzip
import json
import math
from collections import defaultdict
from pathlib import Path
from typing import Callable, NamedTuple

import numpy as np

from core.analytics import distances_m
from core.exceptions import StorageError
from core.geo import METRES_PER_DEG_LAT, haversine_m
from core.models import RoadSegment

CELL_DEG = 0.002  # ~220 m grid cells for the spatial indexes


class Edge(NamedTuple):
    source: int
    target: int
    length_m: float
    highway: str  # OpenStreetMap road class, e.g. "primary", "footway"
    name: str
    points: list  # [[lat, lng], ...] from source to target
    key: str  # stable ID "fromOsmId-toOsmId"


class Snap(NamedTuple):
    edge: int
    fraction: float  # 0 at the edge's start, 1 at its end
    lat: float
    lng: float
    distance_m: float
    head: list  # edge points before the snapped point
    tail: list  # edge points after it


def _cell(lat: float, lng: float) -> tuple[int, int]:
    return (math.floor(lat / CELL_DEG), math.floor(lng / CELL_DEG))


def _cells_around(lat: float, lng: float, radius_m: float) -> list[tuple[int, int]]:
    reach = int(radius_m / (CELL_DEG * METRES_PER_DEG_LAT)) + 1
    row, col = _cell(lat, lng)
    return [(row + dr, col + dc) for dr in range(-reach, reach + 1) for dc in range(-reach, reach + 1)]


def bearing(a: list, b: list) -> float:
    """Compass direction from point a to point b, 0-360 degrees (0 = north)."""
    lat1, lat2 = math.radians(a[0]), math.radians(b[0])
    d_lng = math.radians(b[1] - a[1])
    x = math.sin(d_lng) * math.cos(lat2)
    y = math.cos(lat1) * math.sin(lat2) - math.sin(lat1) * math.cos(lat2) * math.cos(d_lng)
    return (math.degrees(math.atan2(x, y)) + 360) % 360


class RoadGraph:
    def __init__(self, nodes: list, edges: list, name: str = "drive"):
        """``nodes``: [osm_id, lat, lng]; ``edges``: [from_osm, to_osm, length_m, highway, name, points]."""
        if not nodes or not edges:
            raise StorageError("Road graph is empty")
        self.name = name
        self.osm_ids = [int(n[0]) for n in nodes]
        self.index = {osm_id: i for i, osm_id in enumerate(self.osm_ids)}
        # lists for fast access in the search loop, arrays for NumPy distance work
        self.lat_list = [float(n[1]) for n in nodes]
        self.lng_list = [float(n[2]) for n in nodes]
        self.lats = np.array(self.lat_list)
        self.lngs = np.array(self.lng_list)

        self.edges: list[Edge] = []
        self.outgoing: list[list[int]] = [[] for _ in nodes]
        self.incoming: list[list[int]] = [[] for _ in nodes]
        self.edge_by_key: dict[str, int] = {}
        self.edge_by_pair: dict[tuple[int, int], int] = {}
        for raw in edges:
            source, target = self.index.get(int(raw[0])), self.index.get(int(raw[1]))
            if source is None or target is None or source == target:
                continue
            points = raw[5] if len(raw) > 5 and raw[5] else [[nodes[source][1], nodes[source][2]],
                                                             [nodes[target][1], nodes[target][2]]]
            edge = Edge(source, target, max(float(raw[2]), 0.1), raw[3] or "unclassified", raw[4] or "",
                        points, f"{raw[0]}-{raw[1]}")
            position = len(self.edges)
            self.edges.append(edge)
            self.outgoing[source].append(position)
            self.incoming[target].append(position)
            self.edge_by_key[edge.key] = position
            self.edge_by_pair[(source, target)] = position
        self._build_indexes()

    def _build_indexes(self) -> None:
        """Grid cell -> edge points (for snapping) and grid cell -> edge middles (for road status)."""
        self.point_cells: dict[tuple[int, int], list[tuple[int, int]]] = defaultdict(list)
        self.middle_cells: dict[tuple[int, int], list[int]] = defaultdict(list)
        self.middles: list[tuple[float, float]] = []
        for index, edge in enumerate(self.edges):
            for vertex, (lat, lng) in enumerate(edge.points):
                self.point_cells[_cell(lat, lng)].append((index, vertex))
            middle = edge.points[len(edge.points) // 2] if len(edge.points) > 2 else [
                (edge.points[0][0] + edge.points[-1][0]) / 2, (edge.points[0][1] + edge.points[-1][1]) / 2]
            self.middles.append((middle[0], middle[1]))
            self.middle_cells[_cell(middle[0], middle[1])].append(index)

    @classmethod
    def load(cls, path: str | Path, name: str = "drive") -> "RoadGraph":
        try:
            with gzip.open(path, "rt", encoding="utf-8") as handle:
                data = json.load(handle)
            return cls(data["nodes"], data["edges"], name)
        except FileNotFoundError:
            raise StorageError(f"Road graph file {path} not found; run tools/extract_dhaka_graph.py") from None
        except (OSError, ValueError, KeyError, IndexError, TypeError) as exc:
            raise StorageError(f"Road graph file {path} is damaged: {exc}") from exc

    @property
    def node_count(self) -> int:
        return len(self.osm_ids)

    def position(self, node: int) -> tuple[float, float]:
        return self.lat_list[node], self.lng_list[node]

    def nearest_node(self, lat: float, lng: float) -> tuple[int, float]:
        """Closest junction to a point: (node index, metres). One NumPy pass over all nodes."""
        dist = distances_m(lat, lng, self.lats, self.lngs)
        node = int(np.argmin(dist))
        return node, float(dist[node])

    def edges_at(self, node: int) -> list[int]:
        return self.outgoing[node] + self.incoming[node]

    def reverse_of(self, edge_index: int) -> int | None:
        edge = self.edges[edge_index]
        return self.edge_by_pair.get((edge.target, edge.source))

    def snap(self, lat: float, lng: float, allowed: Callable[[int], bool] | None = None,
             max_m: float = 1000) -> Snap | None:
        """The nearest point on any allowed road, or None if none is within ``max_m``."""
        for radius in (150, 400, max_m):
            candidates = []
            for cell in _cells_around(lat, lng, radius):
                for edge_index, vertex in self.point_cells.get(cell, ()):
                    if allowed is None or allowed(edge_index):
                        candidates.append((edge_index, vertex))
            if candidates:
                break
        else:
            return None

        cos_lat = math.cos(math.radians(lat))

        def xy(point) -> tuple[float, float]:  # metres from the query point, flat-earth approximation
            return ((point[1] - lng) * METRES_PER_DEG_LAT * cos_lat, (point[0] - lat) * METRES_PER_DEG_LAT)

        best = None  # (distance, edge, segment start vertex, t along segment)
        for edge_index, vertex in candidates:
            points = self.edges[edge_index].points
            for start in (vertex - 1, vertex):
                if start < 0 or start + 1 >= len(points):
                    continue
                ax, ay = xy(points[start])
                bx, by = xy(points[start + 1])
                dx, dy = bx - ax, by - ay
                length_sq = dx * dx + dy * dy
                t = 0.0 if length_sq == 0 else max(0.0, min(1.0, -(ax * dx + ay * dy) / length_sq))
                px, py = ax + t * dx, ay + t * dy
                distance = math.hypot(px, py)
                if best is None or distance < best[0]:
                    best = (distance, edge_index, start, t)
        if best is None or best[0] > max_m:
            return None

        distance, edge_index, start, t = best
        points = self.edges[edge_index].points
        a, b = points[start], points[start + 1]
        snapped = [a[0] + t * (b[0] - a[0]), a[1] + t * (b[1] - a[1])]
        lengths = [haversine_m(*points[i], *points[i + 1]) for i in range(len(points) - 1)]
        total = sum(lengths) or 1.0
        along = sum(lengths[:start]) + t * lengths[start]
        return Snap(edge_index, along / total, snapped[0], snapped[1], distance,
                    points[:start + 1] + [snapped], [snapped] + points[start + 1:])

    def edges_along(self, polyline: list, radius_m: float = 25) -> set[int]:
        """Edges whose middle point is within radius_m of the line (so side streets
        that only touch it at a junction are left out)."""
        dense = []
        for i in range(len(polyline) - 1):  # a point every ~10 m along the line
            a, b = polyline[i], polyline[i + 1]
            steps = max(1, int(haversine_m(*a, *b) // 10))
            dense.extend([a[0] + (b[0] - a[0]) * k / steps, a[1] + (b[1] - a[1]) * k / steps] for k in range(steps))
        dense.append(polyline[-1])

        found = set()
        for lat, lng in dense:
            for cell in _cells_around(lat, lng, radius_m):
                for edge_index in self.middle_cells.get(cell, ()):
                    if edge_index not in found and haversine_m(lat, lng, *self.middles[edge_index]) <= radius_m:
                        found.add(edge_index)
        return found

    def segment_at(self, lat: float, lng: float) -> RoadSegment | None:
        """A new (unsaved) RoadSegment for the road nearest to a point, covering both directions."""
        snap = self.snap(lat, lng, max_m=300)
        if snap is None:
            return None
        edge = self.edges[snap.edge]
        keys = [edge.key]
        reverse = self.reverse_of(snap.edge)
        if reverse is not None:
            keys.append(self.edges[reverse].key)
        return RoadSegment(edge.name or edge.highway.replace("_", " ").title(), edge.points,
                           edge_ids=keys, length_m=round(edge.length_m, 1))
