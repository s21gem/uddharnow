"""Midterm triage: a weighted score from simple, explainable rules.

score = 0.4 x urgency + 0.3 x keywords + 0.2 x road impact + 0.1 x duplicates
Each part is 0-100, so the score is 0-100 too.
"""

from core.constants import ROAD_IMPACT_POINTS, URGENCY_POINTS
from core.models import Report, priority_band
from core.triage.base import BaseTriageEngine, TriageResult

WEIGHTS = {"urgency": 0.4, "keywords": 0.3, "road": 0.2, "duplicates": 0.1}

# Danger words in English, Bangla and Banglish -> points (0-100).
KEYWORDS = {
    "trapped": 100, "atke": 100, "আটকে": 100, "unconscious": 100, "not responding": 100,
    "collapsed": 90, "bleeding": 90, "rokto": 90, "রক্ত": 90, "gas leak": 90, "explosion": 90,
    "fire": 80, "agun": 80, "আগুন": 80, "flames": 80, "smoke": 70, "dhoya": 70, "ধোঁয়া": 70,
    "injured": 70, "aghat": 70, "pregnant": 70, "child": 60, "elderly": 60, "electric": 60,
    "wall": 50, "debris": 50, "deep water": 60, "flood": 40, "pani": 40, "পানি": 40,
    "waterlogging": 40, "blocked": 30, "accident": 50, "collision": 50,
}

DUPLICATE_POINTS_EACH = 25          # each similar nearby report adds 25, up to 100


class RuleTriageEngine(BaseTriageEngine):
    name = "rule"

    def keyword_points(self, text: str) -> tuple[int, list[str]]:
        """Highest-scoring danger word found in the text, plus every word that matched."""
        lowered = text.lower()
        found = [word for word in KEYWORDS if word in lowered]
        best = max((KEYWORDS[word] for word in found), default=0)
        return best, found

    def assess(self, report: Report, duplicate_count: int = 0) -> TriageResult:
        urgency = URGENCY_POINTS[report.reported_urgency]
        keywords, found = self.keyword_points(report.description)
        road = ROAD_IMPACT_POINTS[report.road_impact]
        duplicates = min(100, max(0, duplicate_count) * DUPLICATE_POINTS_EACH)

        score = (WEIGHTS["urgency"] * urgency + WEIGHTS["keywords"] * keywords
                 + WEIGHTS["road"] * road + WEIGHTS["duplicates"] * duplicates)
        score = round(score, 1)

        reasons = [f"reported {report.reported_urgency.lower()}"]
        if found:
            reasons.append("words: " + ", ".join(found[:3]))
        if road:
            reasons.append(f"road {report.road_impact.lower()}")
        if duplicate_count:
            reasons.append(f"{duplicate_count} similar report(s) nearby")
        return TriageResult(score, priority_band(score), tuple(reasons))
