"""Managers coordinate records, rules and storage for one area of the app."""

from core.managers.auth_manager import AuthManager
from core.managers.incident_manager import IncidentManager
from core.managers.road_manager import RoadManager
from core.managers.unit_manager import UnitManager

__all__ = ["AuthManager", "IncidentManager", "RoadManager", "UnitManager"]
