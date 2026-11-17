"""The Dhaka road network held in memory.

Nodes are junctions, edges are one-way stretches of road between them (a
two-way road is two edges). The file is produced once by
tools/extract_dhaka_graph.py; here it is read with gzip and json only.
"""

import gzip
import json
from pathlib import Path
from typing import NamedTuple

import numpy as np

from core.analytics import distances_m
from core.exceptions import StorageError
from core.models import RoadSegment


class Edge(NamedTuple):
    source: int          # node index
    target: int          # node index
    length_m: float
    highway: str         # road class from OpenStreetMap, e.g. "primary"
    name: str
    points: list         # [[lat, lng], ...] along the road
    key: str             # stable ID "fromOsmId-toOsmId"


class RoadGraph:
    def __init__(self, nodes: list, edges: list):
        """``nodes``: [osm_id, lat, lng]; ``edges``: [from_osm, to_osm, length_m, highway, name, points]."""
        if not nodes or not edges:
            raise StorageError("Road graph is empty")
        self.osm_ids = [int(n[0]) for n in nodes]
        self.index = {osm_id: i for i, osm_id in enumerate(self.osm_ids)}
        self.lats = np.array([n[1] for n in nodes], dtype=float)
        self.lngs = np.array([n[2] for n in nodes], dtype=float)

        self.edges: list[Edge] = []
        self.outgoing: list[list[int]] = [[] for _ in nodes]     # node -> edge indexes leaving it
        self.incoming: list[list[int]] = [[] for _ in nodes]     # node -> edge indexes arriving
        self.edge_by_key: dict[str, int] = {}
        for raw in edges:
            source, target = self.index.get(int(raw[0])), self.index.get(int(raw[1]))
            if source is None or target is None:
                continue
            points = raw[5] if len(raw) > 5 and raw[5] else [[nodes[source][1], nodes[source][2]],
                                                             [nodes[target][1], nodes[target][2]]]
            edge = Edge(source, target, float(raw[2]), raw[3] or "unclassified", raw[4] or "",
                        points, f"{raw[0]}-{raw[1]}")
            position = len(self.edges)
            self.edges.append(edge)
            self.outgoing[source].append(position)
            self.incoming[target].append(position)
            self.edge_by_key[edge.key] = position

    @classmethod
    def load(cls, path: str | Path) -> "RoadGraph":
        try:
            with gzip.open(path, "rt", encoding="utf-8") as handle:
                data = json.load(handle)
            return cls(data["nodes"], data["edges"])
        except FileNotFoundError:
            raise StorageError(f"Road graph file {path} not found; run tools/extract_dhaka_graph.py") from None
        except (OSError, ValueError, KeyError, IndexError, TypeError) as exc:
            raise StorageError(f"Road graph file {path} is damaged: {exc}") from exc

    @property
    def node_count(self) -> int:
        return len(self.osm_ids)

    def position(self, node: int) -> tuple[float, float]:
        return float(self.lats[node]), float(self.lngs[node])

    def nearest_node(self, lat: float, lng: float) -> tuple[int, float]:
        """Closest junction to a point: (node index, metres). One NumPy pass over all nodes."""
        dist = distances_m(lat, lng, self.lats, self.lngs)
        node = int(np.argmin(dist))
        return node, float(dist[node])

    def edges_at(self, node: int) -> list[int]:
        return self.outgoing[node] + self.incoming[node]

    def segment_at(self, lat: float, lng: float) -> RoadSegment | None:
        """A new (unsaved) RoadSegment for the road nearest to a point.

        It covers the closest edge and its opposite direction, so a blocked
        road is blocked both ways.
        """
        node, metres = self.nearest_node(lat, lng)
        if metres > 300:
            return None
        candidates = self.edges_at(node)
        if not candidates:
            return None

        def midpoint_distance(index: int) -> float:
            points = self.edges[index].points
            mid = points[len(points) // 2]
            return float(distances_m(lat, lng, [mid[0]], [mid[1]])[0])

        best = self.edges[min(candidates, key=midpoint_distance)]
        keys = [best.key]
        reverse_key = f"{self.osm_ids[best.target]}-{self.osm_ids[best.source]}"
        if reverse_key in self.edge_by_key:
            keys.append(reverse_key)
        return RoadSegment(best.name or best.highway.replace("_", " ").title(), best.points,
                           edge_ids=keys, length_m=round(best.length_m, 1))
