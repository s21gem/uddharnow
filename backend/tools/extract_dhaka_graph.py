"""Download the Dhaka drivable road network from OpenStreetMap, once.

Run from the backend folder with the tools environment:
    .venv-tools\\Scripts\\python tools\\extract_dhaka_graph.py

Output: data/graph/dhaka_drive.json.gz, a plain JSON file the core loads with
the standard library. The core never imports osmnx; this tool only prepares
data. Map data (c) OpenStreetMap contributors, ODbL.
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

OUTPUT = GRAPH_DIR / "dhaka_drive.json.gz"


def first(value):
    """OSM tags can be a list after simplification; keep the first value."""
    if isinstance(value, list):
        return value[0] if value else None
    return value


def main() -> None:
    min_lat, min_lng, max_lat, max_lng = SERVICE_BBOX
    ox.settings.use_cache = True
    ox.settings.log_console = False
    started = time.perf_counter()
    print(f"Downloading drive network for bbox {SERVICE_BBOX} ...")
    graph = ox.graph_from_bbox((min_lng, min_lat, max_lng, max_lat), network_type="drive", simplify=True)
    print(f"  {graph.number_of_nodes():,} nodes, {graph.number_of_edges():,} edges "
          f"in {time.perf_counter() - started:.0f} s")

    nodes = [[int(node), round(data["y"], 6), round(data["x"], 6)] for node, data in graph.nodes(data=True)]

    # Keep the shortest edge between each ordered pair of nodes.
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

    payload = {
        "meta": {
            "source": "OpenStreetMap via osmnx",
            "license": "ODbL, (c) OpenStreetMap contributors",
            "network_type": "drive",
            "bbox": SERVICE_BBOX,
            "created_at": datetime.now(timezone.utc).isoformat(timespec="seconds"),
            "osmnx_version": ox.__version__,
        },
        "node_columns": ["osm_id", "lat", "lng"],
        "edge_columns": ["from", "to", "length_m", "highway", "name", "points"],
        "nodes": nodes,
        "edges": edges,
    }
    OUTPUT.parent.mkdir(parents=True, exist_ok=True)
    with gzip.open(OUTPUT, "wt", encoding="utf-8") as handle:
        json.dump(payload, handle, ensure_ascii=False, separators=(",", ":"))
    size_mb = OUTPUT.stat().st_size / 1_048_576
    print(f"Saved {len(nodes):,} nodes and {len(edges):,} edges to {OUTPUT} ({size_mb:.1f} MB)")


if __name__ == "__main__":
    main()
