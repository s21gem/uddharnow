"""Fixed values used across UddharNow.

Tuples hold value sets that never change while the program runs.
Dictionaries hold rules as data, so a rule can change without touching code.
"""

# ---------------------------------------------------------------------------
# Value sets (tuples)
# ---------------------------------------------------------------------------
ROLES = ("CITIZEN", "DISPATCHER", "RESPONDER")
LANGUAGES = ("en", "bn")

CATEGORIES = ("FIRE", "FLOOD", "ACCIDENT", "MEDICAL", "COLLAPSE", "ROADBLOCK", "OTHER")
URGENCY_LEVELS = ("LOW", "MEDIUM", "HIGH", "CRITICAL")
ROAD_IMPACTS = ("NONE", "PARTIAL", "BLOCKED")
REPORT_STATUSES = ("SUBMITTED", "VERIFIED", "DISPATCHED", "RESOLVED", "REJECTED")
OPEN_STATUSES = ("SUBMITTED", "VERIFIED", "DISPATCHED")

UNIT_TYPES = ("FIRE_ENGINE", "AMBULANCE", "RESCUE_SQUAD", "VOLUNTEER")
UNIT_STATUSES = ("AVAILABLE", "EN_ROUTE", "ON_SCENE", "OFFLINE")

ROAD_STATUSES = ("CLEAR", "PARTIAL", "BLOCKED")
TRAVEL_MODES = ("WALK", "RICKSHAW_BIKE", "CAR", "BUS")

# Service area: Dhaka city. (min_lat, min_lng, max_lat, max_lng). To be confirmed.
SERVICE_BBOX = (23.66, 90.33, 23.90, 90.51)

# ---------------------------------------------------------------------------
# Limits
# ---------------------------------------------------------------------------
NAME_MIN, NAME_MAX = 2, 60
DESCRIPTION_MIN, DESCRIPTION_MAX = 10, 500
PASSWORD_MIN = 8
MAX_FAILED_LOGINS = 5
LOCK_MINUTES = 5
PHOTO_MAX_BYTES = 5 * 1024 * 1024

DUPLICATE_RADIUS_M = 150
DUPLICATE_WINDOW_MIN = 30
GRID_CELL_DEG = 0.01          # about 1.1 km; used for "near me" lookups in SQLite

# ---------------------------------------------------------------------------
# Rules as data (dictionaries)
# ---------------------------------------------------------------------------
# Legal status moves for reports and incidents.
TRANSITIONS = {
    "SUBMITTED": ("VERIFIED", "REJECTED"),
    "VERIFIED": ("DISPATCHED", "RESOLVED", "REJECTED"),
    "DISPATCHED": ("RESOLVED", "VERIFIED"),      # back to VERIFIED on recall
    "RESOLVED": (),
    "REJECTED": (),
}

# Legal status moves for response units.
UNIT_TRANSITIONS = {
    "AVAILABLE": ("EN_ROUTE", "OFFLINE"),
    "EN_ROUTE": ("ON_SCENE", "AVAILABLE"),
    "ON_SCENE": ("AVAILABLE",),
    "OFFLINE": ("AVAILABLE",),
}

# Which unit types can serve which incident category.
UNITS_FOR = {
    "FIRE": ("FIRE_ENGINE", "RESCUE_SQUAD"),
    "FLOOD": ("RESCUE_SQUAD", "VOLUNTEER"),
    "ACCIDENT": ("AMBULANCE", "RESCUE_SQUAD"),
    "MEDICAL": ("AMBULANCE",),
    "COLLAPSE": ("RESCUE_SQUAD", "FIRE_ENGINE"),
    "ROADBLOCK": ("VOLUNTEER", "RESCUE_SQUAD"),
    "OTHER": ("VOLUNTEER", "RESCUE_SQUAD"),
}

# Points (0-100) used by the rule-based priority score.
URGENCY_POINTS = {"LOW": 10, "MEDIUM": 40, "HIGH": 70, "CRITICAL": 100}
ROAD_IMPACT_POINTS = {"NONE": 0, "PARTIAL": 50, "BLOCKED": 100}

# Score bands, checked from the top: (lowest score, priority).
PRIORITY_BANDS = ((75, "CRITICAL"), (50, "HIGH"), (25, "MEDIUM"), (0, "LOW"))

# Order of seriousness, used to pick the worse of two values.
ROAD_SEVERITY = {"CLEAR": 0, "PARTIAL": 1, "BLOCKED": 2}
URGENCY_RANK = {"LOW": 0, "MEDIUM": 1, "HIGH": 2, "CRITICAL": 3}

# Road votes
VOTE_COOLDOWN_MIN = 15        # one vote per user per segment in this window
VOTE_WINDOW_MIN = 30          # only recent votes count
VOTE_MIN_COUNT = 3            # votes needed before the crowd can change a status
ROAD_MATCH_RADIUS_M = 60      # a report affects road segments this close
AUTO_REOPEN_MIN = 30          # quiet time after an incident is resolved

# Guests and sessions
GUEST_REPORTS_PER_HOUR = 3
SESSION_HOURS = 12

# Route cost multiplier by (road status, travel mode). None = cannot pass.
# Starting proposal; tune with the team.
COST_MULTIPLIER = {
    ("CLEAR", "CAR"): 1.0, ("PARTIAL", "CAR"): 3.0, ("BLOCKED", "CAR"): None,
    ("CLEAR", "BUS"): 1.0, ("PARTIAL", "BUS"): 2.0, ("BLOCKED", "BUS"): None,
    ("CLEAR", "RICKSHAW_BIKE"): 1.0, ("PARTIAL", "RICKSHAW_BIKE"): None, ("BLOCKED", "RICKSHAW_BIKE"): None,
    ("CLEAR", "WALK"): 1.0, ("PARTIAL", "WALK"): 1.5, ("BLOCKED", "WALK"): 4.0,
}
