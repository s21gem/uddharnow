"""Export records to CSV files that open in Excel or Google Sheets."""

import csv
import json
import os
import tempfile
from pathlib import Path

from core.exceptions import StorageError


def _cell(value) -> str:
    """Turn a value into one CSV cell: lists of plain values are joined with '; '."""
    if value is None:
        return ""
    if isinstance(value, (list, tuple)):
        if all(not isinstance(v, (dict, list, tuple)) for v in value):
            return "; ".join(str(v) for v in value)
        return json.dumps(value, ensure_ascii=False)
    if isinstance(value, dict):
        return json.dumps(value, ensure_ascii=False)
    return str(value)


def export_csv(path: str | Path, records: list[dict], columns: tuple[str, ...] | list[str]) -> Path:
    """Write ``records`` with the given ``columns`` (in that order). Returns the path."""
    path = Path(path)
    if not columns:
        raise StorageError("CSV export needs at least one column")
    try:
        path.parent.mkdir(parents=True, exist_ok=True)
        fd, tmp_name = tempfile.mkstemp(prefix=path.name, suffix=".tmp", dir=path.parent)
        try:
            # utf-8-sig adds a BOM so Excel shows Bangla text correctly
            with os.fdopen(fd, "w", encoding="utf-8-sig", newline="") as handle:
                writer = csv.writer(handle)
                writer.writerow(columns)
                for record in records:
                    writer.writerow([_cell(record.get(col)) for col in columns])
            os.replace(tmp_name, path)
        finally:
            if os.path.exists(tmp_name):
                os.remove(tmp_name)
    except OSError as exc:
        raise StorageError(f"Cannot write {path}: {exc}") from exc
    return path
