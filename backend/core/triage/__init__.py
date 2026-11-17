"""Triage engines decide how urgent a report is (Strategy pattern).

Choose the engine by name, e.g. from the TRIAGE_ENGINE setting. The final
term registers a model-based engine here; nothing else changes.
"""

from core.triage.base import BaseTriageEngine, TriageResult
from core.triage.rule_engine import RuleTriageEngine

ENGINES: dict[str, type[BaseTriageEngine]] = {"rule": RuleTriageEngine}


def get_engine(name: str = "rule") -> BaseTriageEngine:
    if name not in ENGINES:
        raise ValueError(f"Unknown triage engine {name!r}; available: {', '.join(ENGINES)}")
    return ENGINES[name]()


__all__ = ["BaseTriageEngine", "TriageResult", "RuleTriageEngine", "get_engine", "ENGINES"]
