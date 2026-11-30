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
        if (a, b) != (4, 5):  # 4 -> 5 is one-way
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
    assert car.edge_keys == ["5-6"]  # 3x slower but still the best
    assert "5-6" not in rickshaw.edge_keys


def test_one_way_applies_to_cars_not_walkers(router):
    car = router.safe_route(*pos(5), *pos(4), "CAR")
    walk = router.safe_route(*pos(5), *pos(4), "WALK")
    assert car.edge_keys != ["5-4"] and len(car.edge_keys) == 3
    assert walk.edge_keys == ["4-5"]  # walked against the one-way edge


def test_destination_on_closed_road_is_reached_from_nearest_open_road(router):
    # Every road into junction 6 is closed, for example by the incident a unit is sent to.
    closed = {key: "BLOCKED" for key in ("3-6", "6-3", "5-6", "6-5", "6-9", "9-6")}
    route = router.safe_route(*pos(1), *pos(6), "CAR", closed)
    assert not set(route.edge_keys) & set(closed)
    assert haversine_m(*route.polyline[-1], *pos(6)) < 400


def test_no_route_when_every_road_is_closed(router):
    closed = {f"{a}-{b}": "BLOCKED" for a in range(1, 10) for b in range(1, 10)}
    with pytest.raises(NoRouteError):
        router.safe_route(*pos(1), *pos(6), "CAR", closed)


def test_same_place_and_far_away(router):
    with pytest.raises(NoRouteError):
        router.safe_route(*pos(5), *pos(5), "CAR")
    with pytest.raises(NoRouteError):
        router.safe_route(23.70, 90.45, *pos(5), "CAR")  # several km from this tiny graph


def test_segment_at_covers_both_directions():
    graph = build_graph()
    lat = (pos(2)[0] + pos(5)[0]) / 2
    segment = graph.segment_at(lat, pos(2)[1])
    assert sorted(segment.edge_ids) == ["2-5", "5-2"]


def test_missing_graph_file(tmp_path):
    with pytest.raises(StorageError):
        RoadGraph.load(tmp_path / "missing.json.gz")


from datetime import datetime, timezone

from core.routing.router import route_to_dict


def mid(a: int, b: int, share: float = 0.5) -> tuple[float, float]:
    (la, lo), (lb, lob) = pos(a), pos(b)
    return la + (lb - la) * share, lo + (lob - lo) * share


def test_route_starts_mid_street(router):
    route = router.safe_route(*mid(4, 5, 0.3), *mid(5, 6, 0.6), "CAR")
    assert route.polyline[0] == pytest.approx(list(mid(4, 5, 0.3)), abs=1e-5)
    assert route.polyline[-1] == pytest.approx(list(mid(5, 6, 0.6)), abs=1e-5)
    # 70 % of road 4-5 plus 60 % of road 5-6, about 0.7*220 + 0.6*220 m
    assert 250 < route.distance_m < 320


def test_same_road_goes_straight_there(router):
    route = router.safe_route(*mid(4, 5, 0.2), *mid(4, 5, 0.8), "CAR")
    assert route.edge_keys == ["4-5"] and 120 < route.distance_m < 140


def test_blocked_line_closes_both_directions(router):
    line = [list(pos(5)), list(pos(6))]
    car = router.safe_route(*pos(4), *pos(6), "CAR", road_lines=[(line, "BLOCKED")])
    car_back = router.safe_route(*pos(6), *pos(4), "CAR", road_lines=[(line, "BLOCKED")])
    walk_along = router.safe_route(*mid(5, 6, 0.2), *mid(5, 6, 0.8), "WALK", road_lines=[(line, "BLOCKED")])
    assert "5-6" not in car.edge_keys and car.avoided >= 1
    assert "6-5" not in car_back.edge_keys  # the reverse direction is closed too
    assert walk_along.edge_keys == ["5-6"]  # walkers may still pass, just slower


def test_alternatives_are_different_and_not_much_slower(router):
    route = router.safe_route(*pos(1), *pos(9), "CAR", alternatives=2)
    assert route.alternatives
    for alt in route.alternatives:
        assert alt.edge_keys != route.edge_keys
        assert alt.minutes <= route.minutes * 1.4


def test_directions_name_roads_and_turns(router):
    line = [list(pos(1)), list(pos(2))]  # close the northern way round
    route = router.safe_route(*pos(4), *pos(3), "CAR", road_lines=[(line, "BLOCKED")])
    maneuvers = [s.maneuver for s in route.steps]
    assert maneuvers[0] == "depart" and maneuvers[-1] == "arrive"
    assert route.steps[0].instruction == "Head east on Road 4-5"
    assert "left" in maneuvers  # east along row B, then north = a left turn


def test_rickshaw_cannot_use_trunk_roads():
    nodes = [[1, *pos(1)], [2, *pos(2)], [3, *pos(3)]]
    edges = [[1, 2, 220, "trunk", "Main Road", [list(pos(1)), list(pos(2))]],
             [2, 3, 220, "residential", "Lane", [list(pos(2)), list(pos(3))]]]
    router = SafeRouter(RoadGraph(nodes, edges))
    rickshaw = router.safe_route(*pos(1), *pos(3), "RICKSHAW_BIKE")
    assert "1-2" not in rickshaw.edge_keys  # joins at the lane instead
    assert router.safe_route(*pos(1), *pos(3), "CAR").edge_keys == ["1-2", "2-3"]


def test_rush_hour_makes_car_trips_slower(router):
    night = router.safe_route(*pos(4), *pos(6), "CAR", depart_at=datetime(2026, 11, 20, 20, 0, tzinfo=timezone.utc))
    rush = router.safe_route(*pos(4), *pos(6), "CAR", depart_at=datetime(2026, 11, 20, 12, 0, tzinfo=timezone.utc))
    walk = router.safe_route(*pos(4), *pos(6), "WALK", depart_at=datetime(2026, 11, 20, 12, 0, tzinfo=timezone.utc))
    assert rush.minutes > night.minutes  # 18:00 vs 02:00 in Dhaka
    assert walk.traffic_factor == 1.0


def test_route_serialises_to_json(router):
    data = route_to_dict(router.safe_route(*pos(1), *pos(9), "CAR", alternatives=1))
    assert data["steps"][0]["maneuver"] == "depart" and isinstance(data["alternatives"], list)


def test_directions_ignore_bangla_english_relabels(router):
    # One straight road tagged in Bangla, then English, then Bangla again, then a real left turn.
    south = [[23.80, 90.37], [23.79, 90.37]]
    legs = [
        ("বেগম রোকেয়া সরণী", "primary", 1600.0, south),
        ("Begum Rokeya Sharani", "primary", 3300.0, [[23.79, 90.37], [23.76, 90.37]]),
        ("বেগম রোকেয়া সরণী", "primary", 700.0, [[23.76, 90.37], [23.75, 90.37]]),
        ("Panthapath", "primary", 500.0, [[23.75, 90.37], [23.75, 90.38]]),
    ]
    steps = router._steps(legs, (23.75, 90.38))
    assert [s.maneuver for s in steps] == ["depart", "left", "arrive"]
    assert steps[0].road == "Begum Rokeya Sharani" and steps[0].distance_m == 5600.0
