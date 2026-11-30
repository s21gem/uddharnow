"""A* routing that avoids closed roads.

Edge cost = length / speed for the mode x multiplier for the road status
(None means the mode cannot pass). Both ends are snapped onto the nearest
usable road. For alternatives, the last route's roads are made 1.6x more
expensive and we search again."""

import heapq
import math
from datetime import datetime, timedelta, timezone
from typing import NamedTuple

from core.constants import COST_MULTIPLIER, ROAD_SEVERITY, TRAVEL_MODES
from core.decorators import profile_stage
from core.exceptions import NoRouteError
from core.geo import haversine_m
from core.routing.graph import RoadGraph, Snap, bearing
from core.validators import validate_choice, validate_coords

CAR_SPEED_KMH = {
    "motorway": 50, "motorway_link": 35, "trunk": 35, "trunk_link": 25, "primary": 25,
    "primary_link": 20, "secondary": 20, "secondary_link": 18, "tertiary": 18, "tertiary_link": 15,
    "residential": 12, "unclassified": 12, "living_street": 8, "service": 8,
}
MODE_SPEED_FACTOR = {"CAR": 1.0, "BUS": 0.8}
FIXED_SPEED_KMH = {"RICKSHAW_BIKE": 10, "WALK": 4.5}

# Road classes a mode may not use at all.
FOOT_ONLY = {"footway", "path", "pedestrian", "steps", "corridor", "elevator", "bridleway", "cycleway", "track"}
FORBIDDEN = {
    "CAR": FOOT_ONLY,
    "BUS": FOOT_ONLY | {"living_street"},
    "RICKSHAW_BIKE": (FOOT_ONLY - {"cycleway", "track"}) | {"motorway", "motorway_link", "trunk", "trunk_link"},
    "WALK": {"motorway", "motorway_link"},
}

# Dhaka traffic: how much slower cars and buses are at each hour (local time). Estimates.
TRAFFIC_BY_HOUR = {**{h: 0.8 for h in range(0, 7)}, 7: 1.2, 8: 1.6, 9: 1.7, 10: 1.5, 11: 1.3, 12: 1.3,
                   13: 1.3, 14: 1.3, 15: 1.4, 16: 1.5, 17: 1.8, 18: 1.9, 19: 1.8, 20: 1.5, 21: 1.2,
                   22: 1.0, 23: 0.9}
DHAKA_TIME = timezone(timedelta(hours=6))

SNAP_LIMIT_M = 1000
CLOSED_REACH_M = 400  # max distance to an open road when a point is on a closed one
ALTERNATIVE_PENALTY = 1.6  # cost factor for roads the previous route used
ALTERNATIVE_MAX_SLOWER = 1.4  # keep an alternative only if at most 40 % slower
ALTERNATIVE_MAX_SHARED = 0.75  # ... and sharing at most 75 % of its length

GOAL = -1  # virtual node standing for the destination point


class Step(NamedTuple):
    maneuver: str  # depart, continue, slight_left, left, sharp_left, uturn, ..., arrive
    instruction: str
    road: str
    distance_m: float
    lat: float
    lng: float


class Route(NamedTuple):
    mode: str
    distance_m: float
    minutes: float  # including the time-of-day traffic factor
    polyline: list
    edge_keys: list
    street_names: list
    avoided: int  # troubled road pieces on the direct way that this route avoids
    extra_m: float  # extra distance compared with the direct way
    steps: list
    traffic_factor: float
    alternatives: list  # other routes (each a Route with no alternatives of its own)


def route_to_dict(route: Route) -> dict:
    data = route._asdict()
    data["steps"] = [step._asdict() for step in route.steps]
    data["alternatives"] = [route_to_dict(alt) for alt in route.alternatives]
    return data


def compass(degrees: float) -> str:
    return ("north", "northeast", "east", "southeast", "south", "southwest", "west", "northwest")[
        int((degrees + 22.5) // 45) % 8]


def same_road(a: str, b: str) -> bool:
    """True for two spellings of one road name, e.g. 'Dhaka-Mymensingh Hwy' and 'Dhaka Mymensingh Hwy'."""
    def key(text: str) -> str:
        return "".join(ch for ch in text.lower() if ch.isalnum())
    return key(a) == key(b)


GENERIC_LABELS = ("unnamed road", "lane", "footpath")


def _is_bangla(text: str) -> bool:
    """True when a road name is written in Bangla script (U+0980 to U+09FF)."""
    return any("ঀ" <= ch <= "৿" for ch in text)


def _slice(points: list, start: float, end: float) -> list:
    """Points of a polyline between two fractions of its length (reversed if end < start)."""
    reverse = end < start
    lo, hi = (end, start) if reverse else (start, end)
    lengths = [haversine_m(*points[i], *points[i + 1]) for i in range(len(points) - 1)]
    total = sum(lengths) or 1.0

    def at(fraction: float) -> tuple[int, list]:
        target, walked = fraction * total, 0.0
        for i, length in enumerate(lengths):
            if walked + length >= target:
                t = 0 if length == 0 else (target - walked) / length
                a, b = points[i], points[i + 1]
                return i, [a[0] + t * (b[0] - a[0]), a[1] + t * (b[1] - a[1])]
            walked += length
        return len(points) - 2, list(points[-1])

    i_lo, p_lo = at(lo)
    i_hi, p_hi = at(hi)
    piece = [p_lo] + points[i_lo + 1:i_hi + 1] + [p_hi]
    return piece[::-1] if reverse else piece


class SafeRouter:
    def __init__(self, graph: RoadGraph, walk_graph: RoadGraph | None = None):
        self.drive = graph
        self.walk = walk_graph or graph
        self._base: dict[tuple[str, str], list] = {}

    def graph_for(self, mode: str) -> RoadGraph:
        return self.drive if mode in ("CAR", "BUS") else self.walk

    def speed_ms(self, highway: str, mode: str) -> float:
        if mode in FIXED_SPEED_KMH:
            return FIXED_SPEED_KMH[mode] / 3.6
        return CAR_SPEED_KMH.get(highway, 12) * MODE_SPEED_FACTOR[mode] / 3.6

    def base_seconds(self, graph: RoadGraph, mode: str) -> list:
        """Travel time of every edge for a mode on clear roads (None = not allowed). Cached."""
        key = (graph.name, mode)
        if key not in self._base:
            banned = FORBIDDEN[mode]
            self._base[key] = [None if edge.highway in banned else edge.length_m / self.speed_ms(edge.highway, mode)
                               for edge in graph.edges]
        return self._base[key]

    def road_statuses(self, graph: RoadGraph, statuses: dict[str, str] | None,
                      road_lines: list | None) -> dict[int, str]:
        """Edge index -> road status, from edge IDs and/or drawn road stretches."""
        result: dict[int, str] = {}

        def mark(index: int, status: str) -> None:
            if status != "CLEAR" and ROAD_SEVERITY[status] > ROAD_SEVERITY[result.get(index, "CLEAR")]:
                result[index] = status

        for key, status in (statuses or {}).items():
            if key in graph.edge_by_key:
                mark(graph.edge_by_key[key], status)
        for polyline, status in (road_lines or []):
            if status != "CLEAR" and len(polyline) >= 2:
                for index in graph.edges_along(polyline):
                    mark(index, status)
        return result

    def costs_for(self, graph: RoadGraph, mode: str, statuses: dict[int, str]) -> list:
        costs = list(self.base_seconds(graph, mode))
        for index, status in statuses.items():
            if costs[index] is not None:
                multiplier = COST_MULTIPLIER[(status, mode)]
                costs[index] = None if multiplier is None else costs[index] * multiplier
        return costs

    def _search(self, graph: RoadGraph, start: Snap, goal: Snap, costs: list, walk: bool, top_speed: float):
        """Return the list of route pieces, or None. A piece is (kind, edge index, details)."""
        edges = graph.edges
        best: dict[int, float] = {}
        came: dict[int, tuple] = {}  # node -> (previous node or None, piece)
        queue: list = []
        goal_lat, goal_lng = goal.lat, goal.lng

        def offer(node: int, cost: float, previous, piece) -> None:
            if cost < best.get(node, math.inf):
                best[node] = cost
                came[node] = (previous, piece)
                estimate = 0.0 if node == GOAL else haversine_m(
                    graph.lat_list[node], graph.lng_list[node], goal_lat, goal_lng) / top_speed
                heapq.heappush(queue, (cost + estimate, cost, node))

        def backward_cost(edge_index: int) -> float | None:
            reverse = graph.reverse_of(edge_index)
            if reverse is not None and costs[reverse] is not None:
                return costs[reverse]
            return costs[edge_index] if walk else None

        # leave the start in either direction along its road
        s, f = start.edge, start.fraction
        if costs[s] is not None:
            offer(edges[s].target, (1 - f) * costs[s], None, ("start_fwd", s, None))
        back = backward_cost(s)
        if back is not None:
            offer(edges[s].source, f * back, None, ("start_back", s, None))

        # start and goal on the same road
        q = goal.fraction if goal.edge == s else (1 - goal.fraction if goal.edge == graph.reverse_of(s) else None)
        if q is not None:
            if q >= f and costs[s] is not None:
                offer(GOAL, (q - f) * costs[s], None, ("direct", s, (f, q)))
            elif q < f and back is not None:
                offer(GOAL, (f - q) * back, None, ("direct", s, (f, q)))

        # ways into the goal
        g, gq = goal.edge, goal.fraction
        arrivals: dict[int, list] = {}
        if costs[g] is not None:
            arrivals.setdefault(edges[g].source, []).append((gq * costs[g], ("goal_fwd", g, None)))
        goal_back = backward_cost(g)
        if goal_back is not None:
            arrivals.setdefault(edges[g].target, []).append(((1 - gq) * goal_back, ("goal_back", g, None)))

        finished: set[int] = set()
        while queue:
            _, cost, node = heapq.heappop(queue)
            if node == GOAL:
                pieces = []
                while node is not None:
                    node, piece = came[node]
                    pieces.append(piece)
                return pieces[::-1]
            if node in finished:
                continue
            finished.add(node)
            for extra, piece in arrivals.get(node, ()):
                offer(GOAL, cost + extra, node, piece)
            for index in graph.outgoing[node]:
                seconds = costs[index]
                if seconds is not None and edges[index].target not in finished:
                    offer(edges[index].target, cost + seconds, node, ("edge", index, False))
            if walk:  # walkers may go against one-way traffic
                for index in graph.incoming[node]:
                    seconds = costs[index]
                    if seconds is not None and edges[index].source not in finished:
                        offer(edges[index].source, cost + seconds, node, ("edge", index, True))
        return None

    def _piece(self, graph: RoadGraph, piece: tuple, start: Snap, goal: Snap) -> tuple[list, float]:
        """(points, fraction of the edge travelled) for one route piece."""
        kind, index, details = piece
        if kind == "edge":
            points = graph.edges[index].points
            return (points[::-1] if details else points), 1.0
        if kind == "start_fwd":
            return start.tail, 1 - start.fraction
        if kind == "start_back":
            return start.head[::-1], start.fraction
        if kind == "goal_fwd":
            return goal.head, goal.fraction
        if kind == "goal_back":
            return goal.tail[::-1], 1 - goal.fraction
        f, q = details  # "direct"
        return _slice(graph.edges[index].points, f, q), abs(q - f)

    @staticmethod
    def _piece_seconds(graph: RoadGraph, piece: tuple, costs: list, walk: bool) -> float:
        """Seconds to travel the whole edge in the direction this piece goes."""
        kind, index, details = piece
        backwards = kind in ("start_back", "goal_back") or (kind == "edge" and details) or (
            kind == "direct" and details[1] < details[0])
        if backwards and not (kind == "edge" and walk):  # cost of the edge going the other way
            reverse = graph.reverse_of(index)
            if reverse is not None and costs[reverse] is not None:
                return costs[reverse]
        return costs[index] or 0.0

    def _describe(self, graph: RoadGraph, pieces: list, start: Snap, goal: Snap, costs: list,
                  walk: bool, mode: str, traffic: float, origin: tuple, destination: tuple) -> dict:
        polyline = [list(origin)] if haversine_m(*origin, start.lat, start.lng) > 3 else []
        legs, keys, used, distance, seconds = [], [], set(), 0.0, 0.0
        for piece in pieces:
            points, share = self._piece(graph, piece, start, goal)
            edge = graph.edges[piece[1]]
            length = edge.length_m * share
            if length < 1:
                continue
            seconds += self._piece_seconds(graph, piece, costs, walk) * share
            distance += length
            keys.append(edge.key)
            used.add(piece[1])
            polyline.extend(points if not polyline else points[1:] if polyline[-1] == points[0] else points)
            legs.append((edge.name, edge.highway, length, points))
        if haversine_m(*destination, goal.lat, goal.lng) > 3:
            polyline.append(list(destination))
        steps = self._steps(legs, destination)
        names = []
        for name, *_ in legs:
            if name and (not names or names[-1] != name):
                names.append(name)
        return {"distance": distance, "minutes": seconds * traffic / 60, "polyline": polyline, "keys": keys,
                "used": used, "names": names, "steps": steps}

    @staticmethod
    def _road_label(name: str, highway: str) -> str:
        if name:
            return name
        if highway in ("footway", "path", "pedestrian", "steps"):
            return "footpath"
        if highway in ("service", "living_street", "track"):
            return "lane"
        return "unnamed road"

    def _steps(self, legs: list, destination: tuple) -> list[Step]:
        """Group consecutive pieces of the same road and describe each turn."""
        groups: list[dict] = []
        for name, highway, length, points in legs:
            label = self._road_label(name, highway)
            if len(points) < 2:
                continue
            if groups and (same_road(groups[-1]["road"], label) or (not name and length < 30)):
                groups[-1]["distance"] += length
                groups[-1]["end"] = bearing(points[-2], points[-1])
                continue
            groups.append({"road": label, "distance": length, "start": bearing(points[0], points[1]),
                           "end": bearing(points[-2], points[-1]), "at": points[0]})
        # pieces under 30 m are joined to the road next to them
        merged: list[dict] = []
        for group in groups:
            if merged and group["distance"] < 30:
                merged[-1]["distance"] += group["distance"]
                merged[-1]["end"] = group["end"]
            elif merged and merged[-1]["distance"] < 30 and len(merged) == 1:
                group["distance"] += merged[-1]["distance"]  # a tiny first piece joins the next road
                group["at"] = merged[-1]["at"]
                merged[-1] = group
            else:
                merged.append(group)
        groups = merged

        # Going straight while only the name changes (Bangla vs English tag,
        # or no name) is the same road, not a new step.
        folded: list[dict] = []
        for group in groups:
            if folded:
                previous = folded[-1]
                turn = abs((group["start"] - previous["end"] + 540) % 360 - 180)
                relabel = (_is_bangla(group["road"]) != _is_bangla(previous["road"])
                           or group["road"] in GENERIC_LABELS or same_road(group["road"], previous["road"]))
                if turn < 25 and relabel:
                    if previous["road"] in GENERIC_LABELS or (group["road"] not in GENERIC_LABELS
                                                              and group["distance"] > previous["distance"]):
                        previous["road"] = group["road"]  # keep the name of the longer stretch
                    previous["distance"] += group["distance"]
                    previous["end"] = group["end"]
                    continue
            folded.append(group)
        groups = folded

        steps = []
        for i, group in enumerate(groups):
            if i == 0:
                maneuver = "depart"
                text = f"Head {compass(group['start'])} on {group['road']}"
            else:
                turn = (group["start"] - groups[i - 1]["end"] + 540) % 360 - 180  # -180..180, + = right
                side = "right" if turn > 0 else "left"
                size = abs(turn)
                if size < 25:
                    maneuver, text = "continue", f"Continue onto {group['road']}"
                elif size < 60:
                    maneuver, text = f"slight_{side}", f"Bear {side} onto {group['road']}"
                elif size < 150:
                    maneuver, text = side, f"Turn {side} onto {group['road']}"
                else:
                    maneuver, text = "uturn", f"Make a U-turn onto {group['road']}"
            steps.append(Step(maneuver, text, group["road"], round(group["distance"], 1), group["at"][0], group["at"][1]))
        steps.append(Step("arrive", "Arrive at your destination", "", 0.0, destination[0], destination[1]))
        return steps

    @staticmethod
    def traffic_factor(mode: str, depart_at: datetime | None = None) -> float:
        if mode not in ("CAR", "BUS"):
            return 1.0
        moment = (depart_at or datetime.now(timezone.utc)).astimezone(DHAKA_TIME)
        return TRAFFIC_BY_HOUR[moment.hour]

    @profile_stage("safe_route")
    def safe_route(self, from_lat, from_lng, to_lat, to_lng, mode: str,
                   statuses: dict[str, str] | None = None, road_lines: list | None = None,
                   alternatives: int = 0, depart_at: datetime | None = None) -> Route:
        """Best route that avoids closed roads, plus up to `alternatives` others.
        
        road_lines is a list of (polyline, status) for blocked or slow roads."""
        mode = validate_choice(mode, TRAVEL_MODES, "mode")
        origin = validate_coords(from_lat, from_lng)
        destination = validate_coords(to_lat, to_lng)
        if haversine_m(*origin, *destination) < 15:
            raise NoRouteError("Start and destination are at the same place")

        graph = self.graph_for(mode)
        walk = mode == "WALK"
        base = self.base_seconds(graph, mode)
        allowed = (lambda index: base[index] is not None)
        start = graph.snap(*origin, allowed=allowed, max_m=SNAP_LIMIT_M)
        goal = graph.snap(*destination, allowed=allowed, max_m=SNAP_LIMIT_M)
        if start is None or goal is None:
            raise NoRouteError(f"Start or destination is too far from any road usable by {mode.lower()}")

        top_speed = (FIXED_SPEED_KMH[mode] if mode in FIXED_SPEED_KMH else max(CAR_SPEED_KMH.values())) / 3.6
        road = self.road_statuses(graph, statuses, road_lines)
        costs = self.costs_for(graph, mode, road)

        # If a point is on a closed road (e.g. the incident that closed it),
        # go to the nearest open road instead.
        def open_road(index: int) -> bool:
            reverse = graph.reverse_of(index)
            return costs[index] is not None or (reverse is not None and costs[reverse] is not None)

        if not open_road(start.edge):
            start = graph.snap(*origin, allowed=open_road, max_m=CLOSED_REACH_M) or start
        if not open_road(goal.edge):
            goal = graph.snap(*destination, allowed=open_road, max_m=CLOSED_REACH_M) or goal
        pieces = self._search(graph, start, goal, costs, walk, top_speed)
        if pieces is None:
            raise NoRouteError(f"No open route by {mode.lower()}; roads on the way are closed")
        traffic = self.traffic_factor(mode, depart_at)
        main = self._describe(graph, pieces, start, goal, costs, walk, mode, traffic, origin, destination)

        # compare with the route we would take if every road were clear
        avoided, extra = 0, 0.0
        if road:
            clear = list(base)
            direct_pieces = self._search(graph, start, goal, clear, walk, top_speed)
            if direct_pieces:
                direct = self._describe(graph, direct_pieces, start, goal, clear, walk, mode, traffic,
                                        origin, destination)
                avoided = sum(1 for index in direct["used"] if index in road and index not in main["used"])
                extra = max(0.0, main["distance"] - direct["distance"])

        alts = []
        penalised = list(costs)
        found = [main]
        for _ in range(max(0, min(alternatives, 3))):
            for index in found[-1]["used"]:
                for i in (index, graph.reverse_of(index)):
                    if i is not None and penalised[i] is not None:
                        penalised[i] *= ALTERNATIVE_PENALTY
            alt_pieces = self._search(graph, start, goal, penalised, walk, top_speed)
            if not alt_pieces:
                break
            alt = self._describe(graph, alt_pieces, start, goal, costs, walk, mode, traffic, origin, destination)
            shared = sum(graph.edges[i].length_m for i in alt["used"] if i in main["used"])
            if (alt["minutes"] <= main["minutes"] * ALTERNATIVE_MAX_SLOWER
                    and shared <= ALTERNATIVE_MAX_SHARED * max(alt["distance"], 1)
                    and all(alt["used"] != other["used"] for other in found)):
                found.append(alt)
                alts.append(self._as_route(alt, mode, traffic, 0, 0.0, []))

        return self._as_route(main, mode, traffic, avoided, extra, alts)

    @staticmethod
    def _as_route(info: dict, mode: str, traffic: float, avoided: int, extra: float, alternatives: list) -> Route:
        return Route(mode, round(info["distance"], 1), round(info["minutes"], 1), info["polyline"], info["keys"],
                     info["names"], avoided, round(extra, 1), info["steps"], traffic, alternatives)
