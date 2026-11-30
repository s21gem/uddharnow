"""JSON save and load. A save goes to a temp file that is then renamed, and the
old file is kept as .bak."""

import json
import logging
import os
import shutil
import tempfile
from pathlib import Path

from core.exceptions import StorageError

log = logging.getLogger(__name__)


def backup_path(path: Path) -> Path:
    return path.with_name(path.name + ".bak")


def save_json(path: str | Path, data) -> Path:
    """Write ``data`` as pretty JSON atomically, keeping the old file as .bak."""
    path = Path(path)
    try:
        path.parent.mkdir(parents=True, exist_ok=True)
        fd, tmp_name = tempfile.mkstemp(prefix=path.name, suffix=".tmp", dir=path.parent)
        try:
            with os.fdopen(fd, "w", encoding="utf-8") as tmp:
                json.dump(data, tmp, ensure_ascii=False, indent=2)
                tmp.flush()
                os.fsync(tmp.fileno())
            if path.exists():
                shutil.copy2(path, backup_path(path))
            os.replace(tmp_name, path)
        finally:
            if os.path.exists(tmp_name):
                os.remove(tmp_name)
    except OSError as exc:
        raise StorageError(f"Cannot write {path}: {exc}") from exc
    return path


def _read(path: Path):
    with open(path, encoding="utf-8") as handle:
        text = handle.read()
    if not text.strip():
        raise ValueError("file is empty")
    return json.loads(text)


def load_json(path: str | Path, default=None):
    """Read JSON. A missing file gives `default`; a damaged one falls back to
    the .bak copy (or `default`), with a warning."""
    path = Path(path)
    if not path.exists():
        log.info("%s not found; starting empty", path)
        return default
    try:
        return _read(path)
    except (ValueError, OSError, UnicodeDecodeError) as exc:  # JSONDecodeError is a ValueError
        log.warning("%s is unreadable (%s); trying backup", path, exc)
    bak = backup_path(path)
    if bak.exists():
        try:
            data = _read(bak)
            log.warning("loaded %s instead", bak)
            return data
        except (ValueError, OSError, UnicodeDecodeError) as exc:
            log.warning("backup %s is unreadable too (%s)", bak, exc)
    return default
