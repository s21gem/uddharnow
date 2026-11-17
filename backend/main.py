"""UddharNow entry point.

    python main.py            console menu (all roles)
    python main.py --api      start the API server and live feed
"""

import logging
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))

from console.menu import ConsoleApp  # noqa: E402
from core.app import UddharApp  # noqa: E402
from core.exceptions import UddharError  # noqa: E402


def main(argv: list[str]) -> int:
    logging.basicConfig(level=logging.WARNING, format="%(levelname)s: %(message)s")
    if "--api" in argv:
        import uvicorn
        from api.settings import Settings
        settings = Settings()
        print(f"UddharNow API on http://{settings.host}:{settings.port}  (docs at /docs, live feed at /ws/feed)")
        uvicorn.run("api.app:create_app", factory=True, host=settings.host, port=settings.port)
        return 0
    try:
        app = UddharApp(load_graph=True)
    except UddharError as exc:
        print(f"Cannot start: {exc.message}")
        return 1
    with app:
        try:
            ConsoleApp(app).run()
        except (EOFError, KeyboardInterrupt):
            print("\nGoodbye.")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
