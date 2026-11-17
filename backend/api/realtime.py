"""Live feed over WebSocket.

The hub subscribes to every core event. When a manager publishes one (from a
worker thread), the hub hands it to the event loop, which pushes it to each
connected client allowed to see it.

Message format:  {"type": "incident.updated", "data": {...}, "at": "2026-11-18T09:00:00+00:00"}
Clients may send "ping"; the server answers {"type": "pong"}.
"""

import asyncio
import logging

from fastapi import WebSocket, WebSocketDisconnect

from core.app import UddharApp
from core.exceptions import AuthenticationError
from core.models import User, to_iso, utc_now

log = logging.getLogger(__name__)

QUEUE_LIMIT = 500             # a client this far behind starts losing messages


class Connection:
    def __init__(self, websocket: WebSocket, user: User | None):
        self.websocket = websocket
        self.user = user
        self.queue: asyncio.Queue = asyncio.Queue(maxsize=QUEUE_LIMIT)


def allowed(user: User | None, topic: str, data: dict) -> bool:
    """Who may see which event."""
    if user is not None and user.role == "DISPATCHER":
        return True
    if topic.startswith("road.") or topic.startswith("incident."):
        return True                                   # public alert information
    if user is None:
        return False
    if topic.startswith("report."):
        return data.get("reporter_id") == user.id
    if topic in ("unit.updated", "mission.assigned"):
        return data.get("user_id") == user.id
    return False


class LiveHub:
    def __init__(self, core: UddharApp):
        self.core = core
        self.connections: set[Connection] = set()
        self.loop: asyncio.AbstractEventLoop | None = None
        core.broker.subscribe("*", self.on_event)

    def start(self, loop: asyncio.AbstractEventLoop) -> None:
        self.loop = loop

    @property
    def client_count(self) -> int:
        return len(self.connections)

    # Called by the broker, possibly from a worker thread.
    def on_event(self, topic: str, data: dict) -> None:
        if self.loop is None or self.loop.is_closed():
            return
        message = {"type": topic, "data": data, "at": to_iso(utc_now())}
        for connection in list(self.connections):
            if allowed(connection.user, topic, data):
                self.loop.call_soon_threadsafe(self._offer, connection, message)

    @staticmethod
    def _offer(connection: Connection, message: dict) -> None:
        try:
            connection.queue.put_nowait(message)
        except asyncio.QueueFull:
            log.warning("live feed queue full; dropping %s", message["type"])

    async def serve(self, websocket: WebSocket, token: str | None) -> None:
        user = None
        if token:
            try:
                user = self.core.auth.user_for_token(token)
            except AuthenticationError:
                await websocket.close(code=4401, reason="invalid or expired token")
                return
        await websocket.accept()
        connection = Connection(websocket, user)
        self.connections.add(connection)
        await websocket.send_json({"type": "hello", "data": {"user_id": user.id if user else None,
                                                             "role": user.role if user else "GUEST"},
                                   "at": to_iso(utc_now())})
        sender = asyncio.create_task(self._send_loop(connection))
        try:
            while True:
                text = await websocket.receive_text()
                if text.strip().lower() == "ping":
                    self._offer(connection, {"type": "pong", "data": {}, "at": to_iso(utc_now())})
        except WebSocketDisconnect:
            pass
        finally:
            self.connections.discard(connection)
            sender.cancel()

    @staticmethod
    async def _send_loop(connection: Connection) -> None:
        try:
            while True:
                message = await connection.queue.get()
                await connection.websocket.send_json(message)
        except (asyncio.CancelledError, WebSocketDisconnect, RuntimeError):
            pass
