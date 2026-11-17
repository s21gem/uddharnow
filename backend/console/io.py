"""Input and output helpers for the console.

``ask`` keeps asking until the answer passes its converter, so a typing
mistake never crashes the program. Type 'q' at any prompt to cancel.
"""

from core.exceptions import UddharError
from core.places import DHAKA_AREAS
from core.validators import parse_float, validate_coords


class Cancelled(Exception):
    """The user typed 'q' to leave the current action."""


def ask(prompt: str, convert=str, allow_blank: bool = False):
    while True:
        raw = input(f"{prompt}: ").strip()
        if raw.lower() in ("q", "quit", "cancel"):
            raise Cancelled
        if raw == "":
            if allow_blank:
                return None
            print("  This is required (or type q to cancel).")
            continue
        try:
            return convert(raw)
        except UddharError as exc:
            print(f"  {exc.message}")
        except ValueError as exc:
            print(f"  {exc}")


def ask_choice(prompt: str, options: tuple | list, allow_blank: bool = False):
    """Pick from a numbered list by number or by name."""
    for number, option in enumerate(options, start=1):
        print(f"   {number}. {option}")

    def convert(raw: str):
        if raw.isdigit() and 1 <= int(raw) <= len(options):
            return options[int(raw) - 1]
        for option in options:
            if raw.lower() == str(option).lower():
                return option
        raise ValueError(f"enter a number from 1 to {len(options)}")

    return ask(prompt, convert, allow_blank)


def ask_yes_no(prompt: str) -> bool:
    def convert(raw: str) -> bool:
        if raw.lower() in ("y", "yes"):
            return True
        if raw.lower() in ("n", "no"):
            return False
        raise ValueError("answer y or n")
    return ask(f"{prompt} (y/n)", convert)


def ask_location() -> tuple[float, float, str]:
    """Choose a known Dhaka area or type exact coordinates. Returns (lat, lng, area)."""
    areas = list(DHAKA_AREAS) + ["Type coordinates"]
    area = ask_choice("Location", areas)
    if area != "Type coordinates":
        lat, lng = DHAKA_AREAS[area]
        return lat, lng, area
    lat = ask("Latitude (e.g. 23.7509)", lambda s: parse_float(s, "latitude"))
    lng = ask("Longitude (e.g. 90.3935)", lambda s: parse_float(s, "longitude"))
    lat, lng = validate_coords(lat, lng)
    return lat, lng, ""


def print_table(rows: list, columns: list[tuple[str, object]]) -> None:
    """Print rows as a text table. Each column is (header, key or function)."""
    if not rows:
        print("  (nothing to show)")
        return
    cells = []
    for row in rows:
        line = []
        for _, key in columns:
            value = key(row) if callable(key) else (row.get(key) if isinstance(row, dict) else getattr(row, key))
            line.append("" if value is None else str(value))
        cells.append(line)
    widths = [min(40, max(len(h), *(len(c[i]) for c in cells))) for i, (h, _) in enumerate(columns)]
    print("  " + "  ".join(h.ljust(w) for (h, _), w in zip(columns, widths)))
    print("  " + "  ".join("-" * w for w in widths))
    for line in cells:
        print("  " + "  ".join(c[:w].ljust(w) for c, w in zip(line, widths)))


def print_dict(title: str, data: dict, indent: int = 2) -> None:
    print(" " * indent + title)
    for key, value in data.items():
        if isinstance(value, dict):
            print_dict(f"{key}:", value, indent + 2)
        else:
            print(" " * (indent + 2) + f"{key}: {value}")
