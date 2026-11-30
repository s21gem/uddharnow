"""Map tiles go through our server and are cached in data/tiles/, so areas
opened once still load without internet."""

import re

import httpx
from fastapi import APIRouter
from fastapi.responses import FileResponse, Response

from core.paths import DATA_DIR

router = APIRouter(tags=["map tiles"])

TILE_DIR = DATA_DIR / "tiles"
UPSTREAM = "https://tile.openstreetmap.org/{z}/{x}/{y}.png"
USER_AGENT = "UddharNow/0.5 (student emergency-response project; github.com/s21gem/uddharnow)"
_client = httpx.Client(timeout=8, headers={"User-Agent": USER_AGENT}, follow_redirects=True)


@router.get("/tiles/{z}/{x}/{y}.png", include_in_schema=False)
def tile(z: int, x: int, y: int):
    if not (0 <= z <= 19 and 0 <= x < 2 ** z and 0 <= y < 2 ** z):
        return Response(status_code=404)
    path = TILE_DIR / str(z) / str(x) / f"{y}.png"
    headers = {"Cache-Control": "public, max-age=604800"}
    if path.exists():
        return FileResponse(path, media_type="image/png", headers=headers)
    try:
        upstream = _client.get(UPSTREAM.format(z=z, x=x, y=y))
    except httpx.HTTPError:
        return Response(status_code=504)  # offline and not cached: the app shows an empty tile
    if upstream.status_code != 200 or not re.match(r"image/", upstream.headers.get("content-type", "")):
        return Response(status_code=502)
    path.parent.mkdir(parents=True, exist_ok=True)
    tmp = path.with_suffix(".tmp")
    tmp.write_bytes(upstream.content)
    tmp.replace(path)
    return Response(upstream.content, media_type="image/png", headers=headers)
