"""Download Dhaka map data from OpenStreetMap, once.

Run from the backend folder with the tools environment:
    .venv-tools\\Scripts\\python tools\\extract_dhaka_graph.py  # everything
    .venv-tools\\Scripts\\python tools\\extract_dhaka_graph.py drive  # one part

Outputs in data/graph/ (plain gzip JSON the core reads with the standard library):
    dhaka_drive.json.gz   roads cars and buses may use (one-way rules kept)
    dhaka_all.json.gz     every public way incl. lanes and footpaths (walk, rickshaw)
    dhaka_places.json.gz  named places: neighbourhoods, hospitals, fire stations, stations

The core never imports osmnx; this tool only prepares data.
Map data (c) OpenStreetMap contributors, ODbL.
"""

import gzip
import json
import sys
import time
from datetime import datetime, timezone
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

import osmnx as ox  # noqa: E402

from core.constants import SERVICE_BBOX  # noqa: E402
from core.paths import GRAPH_DIR  # noqa: E402

PLACE_TAGS = {
    "place": ["suburb", "neighbourhood", "quarter", "locality"],
    "amenity": ["hospital", "fire_station", "police", "university", "bus_station"],
    "railway": ["station"],
    "aeroway": ["aerodrome"],
}


def first(value):
    """OSM tags can be a list after simplification; keep the first value."""
    if isinstance(value, list):
        return value[0] if value else None
    return value


def bbox() -> tuple:
    min_lat, min_lng, max_lat, max_lng = SERVICE_BBOX
    return (min_lng, min_lat, max_lng, max_lat)  # osmnx order: left, bottom, right, top


def save(name: str, payload: dict) -> None:
    path = GRAPH_DIR / name
    path.parent.mkdir(parents=True, exist_ok=True)
    with gzip.open(path, "wt", encoding="utf-8") as handle:
        json.dump(payload, handle, ensure_ascii=False, separators=(",", ":"))
    print(f"  saved {path} ({path.stat().st_size / 1_048_576:.1f} MB)")


def meta(kind: str) -> dict:
    return {"source": "OpenStreetMap via osmnx", "license": "ODbL, (c) OpenStreetMap contributors",
            "kind": kind, "bbox": SERVICE_BBOX, "osmnx_version": ox.__version__,
            "created_at": datetime.now(timezone.utc).isoformat(timespec="seconds")}


def extract_graph(network_type: str, file_name: str) -> None:
    started = time.perf_counter()
    print(f"Downloading '{network_type}' network ...")
    graph = ox.graph_from_bbox(bbox(), network_type=network_type, simplify=True, retain_all=False)
    print(f"  {graph.number_of_nodes():,} nodes, {graph.number_of_edges():,} edges "
          f"in {time.perf_counter() - started:.0f} s")

    nodes = [[int(n), round(d["y"], 6), round(d["x"], 6)] for n, d in graph.nodes(data=True)]
    best: dict[tuple[int, int], dict] = {}
    for u, v, data in graph.edges(data=True):
        length = float(data.get("length", 0.0))
        if (u, v) in best and best[(u, v)]["length"] <= length:
            continue
        geometry = data.get("geometry")
        if geometry is not None:
            points = [[round(y, 6), round(x, 6)] for x, y in geometry.coords]
        else:
            points = [[round(graph.nodes[u]["y"], 6), round(graph.nodes[u]["x"], 6)],
                      [round(graph.nodes[v]["y"], 6), round(graph.nodes[v]["x"], 6)]]
        best[(u, v)] = {"length": length, "highway": first(data.get("highway")) or "unclassified",
                        "name": first(data.get("name")) or "", "points": points}
    edges = [[int(u), int(v), round(e["length"], 1), e["highway"], e["name"], e["points"]]
             for (u, v), e in best.items()]
    save(file_name, {"meta": meta(network_type), "node_columns": ["osm_id", "lat", "lng"],
                     "edge_columns": ["from", "to", "length_m", "highway", "name", "points"],
                     "nodes": nodes, "edges": edges})


def extract_places() -> None:
    print("Downloading named places ...")
    features = ox.features_from_bbox(bbox(), tags=PLACE_TAGS)
    places, seen = [], set()
    for _, row in features.iterrows():
        name = row.get("name:en") if isinstance(row.get("name:en"), str) else None
        local = row.get("name") if isinstance(row.get("name"), str) else None
        if not (name or local):
            continue
        kind = next((str(row.get(tag)) for tag in ("amenity", "railway", "aeroway", "place")
                     if isinstance(row.get(tag), str)), "place")
        point = row.geometry.representative_point()
        key = ((name or local).lower(), kind, round(point.y, 3), round(point.x, 3))
        if key in seen:
            continue
        seen.add(key)
        places.append({"name": name or local, "local_name": local if local != name else None,
                       "kind": kind, "lat": round(point.y, 6), "lng": round(point.x, 6)})
    print(f"  {len(places):,} named places")
    save("dhaka_places.json.gz", {"meta": meta("places"), "places": places})


def main(parts: list[str]) -> None:
    ox.settings.use_cache = True
    ox.settings.log_console = False
    wanted = parts or ["drive", "all", "places"]
    if "drive" in wanted:
        extract_graph("drive", "dhaka_drive.json.gz")
    if "all" in wanted:
        extract_graph("all", "dhaka_all.json.gz")
    if "places" in wanted:
        extract_places()


if __name__ == "__main__":
    main(sys.argv[1:])
