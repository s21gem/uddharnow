"""Triage engines (strategy pattern). get_engine() picks one by name."""

from core.triage.base import BaseTriageEngine, TriageResult
from core.triage.rule_engine import RuleTriageEngine

ENGINES: dict[str, type[BaseTriageEngine]] = {"rule": RuleTriageEngine}


def get_engine(name: str = "rule") -> BaseTriageEngine:
    if name not in ENGINES:
        raise ValueError(f"Unknown triage engine {name!r}; available: {', '.join(ENGINES)}")
    return ENGINES[name]()


__all__ = ["BaseTriageEngine", "TriageResult", "RuleTriageEngine", "get_engine", "ENGINES"]
