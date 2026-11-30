from abc import ABC, abstractmethod
from typing import NamedTuple

from core.models import Report


class TriageResult(NamedTuple):
    score: float  # 0-100
    priority: str  # LOW, MEDIUM, HIGH or CRITICAL
    reasons: tuple


class BaseTriageEngine(ABC):

    name = "base"

    @abstractmethod
    def assess(self, report: Report, duplicate_count: int = 0) -> TriageResult:
        """Score one report. ``duplicate_count`` = similar open reports nearby."""
