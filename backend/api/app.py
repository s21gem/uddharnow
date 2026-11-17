"""FastAPI application factory.

Start with:  python main.py --api
Docs:        http://<server>:8000/docs
"""

import asyncio
import logging
from contextlib import asynccontextmanager

from fastapi import FastAPI, Query, Request, WebSocket
from fastapi.exceptions import RequestValidationError
from fastapi.middleware.cors import CORSMiddleware
from fastapi.responses import JSONResponse
from fastapi.staticfiles import StaticFiles

from api.realtime import LiveHub
from api.routes import ROUTERS
from api.routes.meta import API_VERSION
from api.settings import Settings
from core.app import UddharApp
from core.exceptions import UddharError
from core.paths import UPLOAD_DIR

log = logging.getLogger(__name__)


async def _reopen_roads_forever(core: UddharApp, every_seconds: int) -> None:
    """Background job: reopen roads whose incident has been resolved for a while."""
    while True:
        await asyncio.sleep(every_seconds)
        try:
            await asyncio.to_thread(core.roads.auto_reopen)
        except Exception:                      # noqa: BLE001 - keep the job alive
            log.exception("auto-reopen failed")


def create_app(core: UddharApp | None = None, settings: Settings | None = None) -> FastAPI:
    settings = settings or Settings()

    @asynccontextmanager
    async def lifespan(app: FastAPI):
        owns_core = core is None
        app.state.core = core or UddharApp(triage_engine=settings.triage_engine, load_graph=settings.load_graph)
        app.state.hub = LiveHub(app.state.core)
        app.state.hub.start(asyncio.get_running_loop())
        job = asyncio.create_task(_reopen_roads_forever(app.state.core, settings.auto_reopen_seconds))
        try:
            yield
        finally:
            job.cancel()
            if owns_core:
                app.state.core.close()

    app = FastAPI(title="UddharNow API", version=API_VERSION, lifespan=lifespan,
                  description="Incident reporting, passable-road navigation and emergency dispatch for Dhaka.")
    app.add_middleware(CORSMiddleware, allow_origins=settings.cors_origins, allow_methods=["*"],
                       allow_headers=["*"], allow_credentials=False)

    # ---- one error format for every failure -------------------------------
    @app.exception_handler(UddharError)
    async def uddhar_error(request: Request, exc: UddharError):
        return JSONResponse(status_code=exc.http_status, content={"error": exc.to_dict()})

    @app.exception_handler(RequestValidationError)
    async def shape_error(request: Request, exc: RequestValidationError):
        first = exc.errors()[0] if exc.errors() else {}
        field = ".".join(str(p) for p in first.get("loc", [])[1:]) or "request"
        return JSONResponse(status_code=422, content={"error": {
            "code": "VALIDATION_ERROR", "message": f"{field}: {first.get('msg', 'invalid input')}"}})

    for router in ROUTERS:
        app.include_router(router, prefix="/api/v1")

    @app.websocket("/ws/feed")
    async def live_feed(websocket: WebSocket, token: str | None = Query(None)):
        await websocket.app.state.hub.serve(websocket, token)

    UPLOAD_DIR.mkdir(parents=True, exist_ok=True)
    app.mount("/media", StaticFiles(directory=UPLOAD_DIR), name="media")
    return app
