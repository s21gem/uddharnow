"""Decorators used across the core.

@profile_stage("name")      times a function and appends a row to metrics.csv
@require_role("DISPATCHER") checks the ``actor`` argument before running a method
"""

import csv
import functools
import logging
import time
from datetime import datetime, timezone
from pathlib import Path

from core.exceptions import AuthenticationError, PermissionDeniedError
from core.paths import METRICS_PATH

log = logging.getLogger(__name__)


class MetricsLog:
    """Append-only CSV of stage timings, used for the research paper."""

    COLUMNS = ("timestamp", "stage", "milliseconds", "ok")

    def __init__(self, path: str | Path = METRICS_PATH, enabled: bool = True):
        self.path = Path(path)
        self.enabled = enabled

    def record(self, stage: str, milliseconds: float, ok: bool) -> None:
        if not self.enabled:
            return
        try:
            self.path.parent.mkdir(parents=True, exist_ok=True)
            new_file = not self.path.exists()
            with open(self.path, "a", encoding="utf-8", newline="") as handle:
                writer = csv.writer(handle)
                if new_file:
                    writer.writerow(self.COLUMNS)
                writer.writerow((datetime.now(timezone.utc).isoformat(timespec="milliseconds"),
                                 stage, f"{milliseconds:.3f}", int(ok)))
        except OSError as exc:                     # metrics must never break the app
            log.warning("cannot write metrics: %s", exc)


METRICS = MetricsLog()


def profile_stage(stage: str):
    """Measure how long the decorated function takes and log it as ``stage``."""
    def decorator(func):
        @functools.wraps(func)
        def wrapper(*args, **kwargs):
            start = time.perf_counter()
            ok = False
            try:
                result = func(*args, **kwargs)
                ok = True
                return result
            finally:
                METRICS.record(stage, (time.perf_counter() - start) * 1000, ok)
        return wrapper
    return decorator


def require_role(*roles: str):
    """Allow the method only if its ``actor`` argument (a User) has one of ``roles``."""
    def decorator(func):
        @functools.wraps(func)
        def wrapper(self, actor, *args, **kwargs):
            if actor is None:
                raise AuthenticationError("Please log in first")
            if actor.role not in roles:
                raise PermissionDeniedError(f"{func.__name__} needs role {' or '.join(roles)}")
            return func(self, actor, *args, **kwargs)
        return wrapper
    return decorator
