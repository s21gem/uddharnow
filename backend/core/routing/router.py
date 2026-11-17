"""Hazard-aware A* search over the road graph.

Cost of an edge = travel time in seconds
                = length / speed for the road class and travel mode
                  x a multiplier for the road's current status (or None = closed).
The heuristic is straight-line distance / the fastest possible speed, which
never overestimates, so A* still finds the cheapest route.
"""

import heapq
from typing import NamedTuple

from core.constants import COST_MULTIPLIER, TRAVEL_MODES
from core.decorators import profile_stage
from core.exceptions import NoRouteError
from core.geo import haversine_m
from core.routing.graph import RoadGraph
from core.validators import validate_choice, validate_coords

# Typical car speeds in Dhaka traffic by OpenStreetMap road class (km/h).
# Starting proposal; to be replaced by measured speeds in the final term.
CAR_SPEED_KMH = {
    "motorway": 50, "motorway_link": 35, "trunk": 35, "trunk_link": 25, "primary": 25,
    "primary_link": 20, "secondary": 20, "secondary_link": 18, "tertiary": 18, "tertiary_link": 15,
    "residential": 12, "unclassified": 12, "living_street": 8, "service": 8,
}
MODE_SPEED_FACTOR = {"CAR": 1.0, "BUS": 0.8}           # buses are slower than cars
FIXED_SPEED_KMH = {"RICKSHAW_BIKE": 10, "WALK": 4.5}  # not much affected by road class
SNAP_LIMIT_M = 1000                                   # start/end must be this close to a road


class Route(NamedTuple):
    mode: str
    distance_m: float
    minutes: float
    polyline: list           # [[lat, lng], ...]
    edge_keys: list          # graph edge IDs used
    street_names: list       # distinct street names in order
    avoided: int             # troubled edges on the direct way that this route avoids
    extra_m: float           # extra distance compared with the direct way


class SafeRouter:
    def __init__(self, graph: RoadGraph):
        self.graph = graph
        self.max_speed_ms = max(CAR_SPEED_KMH.values()) / 3.6

    # ------------------------------------------------------------------
    def speed_ms(self, highway: str, mode: str) -> float:
        if mode in FIXED_SPEED_KMH:
            return FIXED_SPEED_KMH[mode] / 3.6
        return CAR_SPEED_KMH.get(highway, 12) * MODE_SPEED_FACTOR[mode] / 3.6

    def edge_seconds(self, edge_index: int, mode: str, statuses: dict[str, str]) -> float | None:
        edge = self.graph.edges[edge_index]
        multiplier = COST_MULTIPLIER[(statuses.get(edge.key, "CLEAR"), mode)]
        if multiplier is None:
            return None
        return edge.length_m / self.speed_ms(edge.highway, mode) * multiplier

    def _neighbours(self, node: int, mode: str):
        """Edges usable from ``node``: walkers may go against one-way traffic."""
        for index in self.graph.outgoing[node]:
            yield index, self.graph.edges[index].target
        if mode == "WALK":
            for index in self.graph.incoming[node]:
                yield index, self.graph.edges[index].source

    # ------------------------------------------------------------------
    def shortest(self, start: int, goal: int, mode: str, statuses: dict[str, str]) -> list[int] | None:
        """A* from node ``start`` to node ``goal``. Returns the list of edge indexes, or None."""
        goal_lat, goal_lng = self.graph.position(goal)
        top_speed = self.max_speed_ms if mode not in FIXED_SPEED_KMH else FIXED_SPEED_KMH[mode] / 3.6

        def estimate(node: int) -> float:
            lat, lng = self.graph.position(node)
            return haversine_m(lat, lng, goal_lat, goal_lng) / top_speed

        best_cost = {start: 0.0}
        came_by: dict[int, tuple[int, int]] = {}          # node -> (previous node, edge index)
        queue = [(estimate(start), 0.0, start)]
        finished = set()
        while queue:
            _, cost, node = heapq.heappop(queue)
            if node == goal:
                path = []
                while node != start:
                    node, edge_index = came_by[node][0], came_by[node][1]
                    path.append(edge_index)
                return path[::-1]
            if node in finished:
                continue
            finished.add(node)
            for edge_index, neighbour in self._neighbours(node, mode):
                seconds = self.edge_seconds(edge_index, mode, statuses)
                if seconds is None or neighbour in finished:
                    continue
                new_cost = cost + seconds
                if new_cost < best_cost.get(neighbour, float("inf")):
                    best_cost[neighbour] = new_cost
                    came_by[neighbour] = (node, edge_index)
                    heapq.heappush(queue, (new_cost + estimate(neighbour), new_cost, neighbour))
        return None

    # ------------------------------------------------------------------
    @profile_stage("safe_route")
    def safe_route(self, from_lat, from_lng, to_lat, to_lng, mode: str,
                   statuses: dict[str, str] | None = None) -> Route:
        """Best route avoiding closed roads, compared with the route that ignores road status."""
        mode = validate_choice(mode, TRAVEL_MODES, "mode")
        from_lat, from_lng = validate_coords(from_lat, from_lng)
        to_lat, to_lng = validate_coords(to_lat, to_lng)
        statuses = statuses or {}
        start, start_gap = self.graph.nearest_node(from_lat, from_lng)
        goal, goal_gap = self.graph.nearest_node(to_lat, to_lng)
        if start_gap > SNAP_LIMIT_M or goal_gap > SNAP_LIMIT_M:
            raise NoRouteError("Start or destination is too far from any mapped road")
        if start == goal:
            raise NoRouteError("Start and destination are at the same place")

        path = self.shortest(start, goal, mode, statuses)
        if path is None:
            raise NoRouteError(f"No open route by {mode.lower()}; roads on the way are closed")
        direct = self.shortest(start, goal, mode, {}) if statuses else path
        return self._describe(path, direct or path, mode, statuses)

    def _describe(self, path: list[int], direct: list[int], mode: str, statuses: dict[str, str]) -> Route:
        edges = [self.graph.edges[i] for i in path]
        distance = sum(e.length_m for e in edges)
        seconds = sum(self.edge_seconds(i, mode, statuses) for i in path)
        polyline, names = [], []
        for edge in edges:
            polyline.extend(edge.points if not polyline else edge.points[1:])
            if edge.name and (not names or names[-1] != edge.name):
                names.append(edge.name)
        used = set(path)
        avoided = sum(1 for i in direct if i not in used and statuses.get(self.graph.edges[i].key, "CLEAR") != "CLEAR")
        direct_distance = sum(self.graph.edges[i].length_m for i in direct)
        return Route(mode, round(distance, 1), round(seconds / 60, 1), polyline,
                     [e.key for e in edges], names, avoided, round(max(0.0, distance - direct_distance), 1))
