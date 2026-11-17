"""Where UddharNow keeps its files. Set UDDHARNOW_DATA_DIR to use another folder."""

import os
from pathlib import Path

BACKEND_DIR = Path(__file__).resolve().parents[1]
DATA_DIR = Path(os.environ.get("UDDHARNOW_DATA_DIR", BACKEND_DIR / "data"))

DB_PATH = DATA_DIR / "uddharnow.db"
SEED_DIR = DATA_DIR / "seed"
BACKUP_DIR = DATA_DIR / "backups"
EXPORT_DIR = DATA_DIR / "exports"
GRAPH_DIR = DATA_DIR / "graph"
UPLOAD_DIR = DATA_DIR / "uploads"
METRICS_PATH = DATA_DIR / "metrics.csv"
