from fastapi import APIRouter, Depends

from api.deps import get_core
from api.schemas import RouteIn
from core.app import UddharApp
from core.exceptions import UddharError

router = APIRouter(prefix="/routes", tags=["routing"])


class RoutingUnavailable(UddharError):
    code = "ROUTING_UNAVAILABLE"
    http_status = 503


@router.post("/safe", summary="Fastest route that avoids closed roads (public)")
def safe_route(body: RouteIn, core: UddharApp = Depends(get_core)):
    if core.router is None:
        raise RoutingUnavailable("The Dhaka road graph is not loaded on this server")
    route = core.router.safe_route(body.from_lat, body.from_lng, body.to_lat, body.to_lng,
                                   body.mode, core.roads.blocked_edges())
    return route._asdict()
