"""Routing tests on a small hand-made grid near Karwan Bazar.

    1 --- 2 --- 3          row A (north)
    |     |     |
    4 --- 5 --- 6          row B
    |     |     |
    7 --- 8 --- 9          row C (south)

Each block is about 220 m. All roads are two-way except 4 -> 5 (one-way east).
"""

import pytest

from core.exceptions import NoRouteError, StorageError
from core.geo import haversine_m
from core.routing import RoadGraph, SafeRouter

BASE_LAT, BASE_LNG, STEP = 23.7509, 90.3935, 0.002


def pos(n: int) -> tuple[float, float]:
    row, col = divmod(n - 1, 3)
    return round(BASE_LAT - row * STEP, 6), round(BASE_LNG + col * STEP, 6)


def build_graph() -> RoadGraph:
    nodes = [[n, *pos(n)] for n in range(1, 10)]
    links = [(1, 2), (2, 3), (4, 5), (5, 6), (7, 8), (8, 9), (1, 4), (4, 7), (2, 5), (5, 8), (3, 6), (6, 9)]
    edges = []
    for a, b in links:
        length = haversine_m(*pos(a), *pos(b))
        name = f"Road {min(a, b)}-{max(a, b)}"
        edges.append([a, b, length, "secondary", name, [list(pos(a)), list(pos(b))]])
        if (a, b) != (4, 5):                                 # 4 -> 5 is one-way
            edges.append([b, a, length, "secondary", name, [list(pos(b)), list(pos(a))]])
    return RoadGraph(nodes, edges)


@pytest.fixture
def router():
    return SafeRouter(build_graph())


def test_straight_route(router):
    route = router.safe_route(*pos(4), *pos(6), "CAR")
    assert route.edge_keys == ["4-5", "5-6"]
    assert route.avoided == 0 and route.extra_m == 0
    assert route.street_names == ["Road 4-5", "Road 5-6"]


def test_blocked_road_forces_detour(router):
    route = router.safe_route(*pos(4), *pos(6), "CAR", {"4-5": "BLOCKED", "5-4": "BLOCKED"})
    assert "4-5" not in route.edge_keys
    assert route.avoided == 1 and route.extra_m > 300


def test_partial_road_closed_to_rickshaw_but_slow_for_car(router):
    statuses = {"5-6": "PARTIAL", "6-5": "PARTIAL"}
    car = router.safe_route(*pos(5), *pos(6), "CAR", statuses)
    rickshaw = router.safe_route(*pos(5), *pos(6), "RICKSHAW_BIKE", statuses)
    assert car.edge_keys == ["5-6"]                  # 3x slower but still the best
    assert "5-6" not in rickshaw.edge_keys


def test_one_way_applies_to_cars_not_walkers(router):
    car = router.safe_route(*pos(5), *pos(4), "CAR")
    walk = router.safe_route(*pos(5), *pos(4), "WALK")
    assert car.edge_keys != ["5-4"] and len(car.edge_keys) == 3
    assert walk.edge_keys == ["4-5"]                  # walked against the one-way edge


def test_no_route_when_destination_cut_off(router):
    closed = {key: "BLOCKED" for key in ("3-6", "6-3", "5-6", "6-5", "6-9", "9-6")}
    with pytest.raises(NoRouteError):
        router.safe_route(*pos(1), *pos(6), "CAR", closed)


def test_same_place_and_far_away(router):
    with pytest.raises(NoRouteError):
        router.safe_route(*pos(5), *pos(5), "CAR")
    with pytest.raises(NoRouteError):
        router.safe_route(23.70, 90.45, *pos(5), "CAR")       # several km from this tiny graph


def test_segment_at_covers_both_directions():
    graph = build_graph()
    lat = (pos(2)[0] + pos(5)[0]) / 2
    segment = graph.segment_at(lat, pos(2)[1])
    assert sorted(segment.edge_ids) == ["2-5", "5-2"]


def test_missing_graph_file(tmp_path):
    with pytest.raises(StorageError):
        RoadGraph.load(tmp_path / "missing.json.gz")
