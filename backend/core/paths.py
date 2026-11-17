"""Where UddharNow keeps its files.

UDDHARNOW_DATA_DIR moves the runtime data (database, backups, uploads,
road graph) - in Docker this is a persistent volume. Seed files ship with
the code and stay where they are unless UDDHARNOW_SEED_DIR says otherwise.
"""

import os
from pathlib import Path

BACKEND_DIR = Path(__file__).resolve().parents[1]
DATA_DIR = Path(os.environ.get("UDDHARNOW_DATA_DIR", BACKEND_DIR / "data"))
SEED_DIR = Path(os.environ.get("UDDHARNOW_SEED_DIR", BACKEND_DIR / "data" / "seed"))

DB_PATH = DATA_DIR / "uddharnow.db"
BACKUP_DIR = DATA_DIR / "backups"
EXPORT_DIR = DATA_DIR / "exports"
GRAPH_DIR = DATA_DIR / "graph"
UPLOAD_DIR = DATA_DIR / "uploads"
METRICS_PATH = DATA_DIR / "metrics.csv"
