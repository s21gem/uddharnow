"""Observer pattern: managers publish events, listeners react.

Managers announce what happened ("incident.updated") without knowing who
listens. The WebSocket feed, the road manager and the research log subscribe.
"""

import logging
from collections import defaultdict
from typing import Callable

log = logging.getLogger(__name__)

Listener = Callable[[str, dict], None]


class EventBroker:
    def __init__(self):
        self._listeners: dict[str, list[Listener]] = defaultdict(list)
        self.history: list[tuple[str, dict]] = []       # recent events, for the console and tests
        self.history_limit = 200

    def subscribe(self, topic: str, listener: Listener) -> None:
        """Listen to one topic, or to every topic with '*'."""
        if listener not in self._listeners[topic]:
            self._listeners[topic].append(listener)

    def unsubscribe(self, topic: str, listener: Listener) -> None:
        if listener in self._listeners.get(topic, []):
            self._listeners[topic].remove(listener)

    def publish(self, topic: str, payload: dict) -> None:
        """Send an event to its listeners. A failing listener never stops the others."""
        self.history.append((topic, payload))
        del self.history[:-self.history_limit]
        for listener in [*self._listeners.get(topic, []), *self._listeners.get("*", [])]:
            try:
                listener(topic, payload)
            except Exception:                  # noqa: BLE001 - listeners must not break publishing
                log.exception("listener for %s failed", topic)
