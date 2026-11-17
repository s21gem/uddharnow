# UddharNow

Smart incident reporting, passable-road navigation and emergency dispatch for Dhaka.
CSC 4162 Programming in Python project (midterm MVP, final-term data science).


## Layout

| Folder | What it holds |
| --- | --- |
| `backend/core` | Models, rules and calculations: plain Python + NumPy (marked code) |
| `backend/storage` | SQLite repositories, JSON seed / backup / restore, CSV export |
| `backend/tools` | Offline tools: seed generator, Dhaka road-graph extraction |
| `backend/tests` | pytest suite |
| `app` | Flutter app for mobile and web (milestone M5) |
| `deploy` | Docker Compose and Caddy (milestone M6) |
| `research` | Notebooks, literature, experiment log, paper drafts |

## Run the backend (Windows)

```bash
cd backend
py -3 -m venv .venv
.venv\Scripts\python -m pip install -r requirements-mid.txt
.venv\Scripts\python main.py
```

The first run builds `data/uddharnow.db` from `data/seed/*.json`.

## Run the API (for the Flutter app)

```bash
cd backend
.venv\Scripts\python main.py --api
```

- API docs: `http://localhost:8000/docs`
- Live feed: `ws://<laptop IP>:8000/ws/feed?token=<session token>` (no token = public alerts only)
- Phones on the same Wi-Fi or hotspot use the laptop's IP, e.g. `http://192.168.0.105:8000`.
  Windows may ask to allow Python through the firewall the first time.
- Settings come from `UDDHARNOW_*` environment variables or `backend/.env`
  (`UDDHARNOW_PORT`, `UDDHARNOW_CORS_ORIGINS`, `UDDHARNOW_LOAD_GRAPH`).

## Tests

```bash
cd backend
.venv\Scripts\python -m pytest
```

## Dhaka road graph (one-time)

The graph file is not in Git (`data/graph/` is ignored). Rebuild it with the
separate tools environment, which needs internet for about 3-4 minutes:

```bash
cd backend
py -3 -m venv .venv-tools
.venv-tools\Scripts\python -m pip install -r requirements-tools.txt
.venv-tools\Scripts\python tools\extract_dhaka_graph.py
```

Result on 2026-11-18: 45,106 junctions and 112,446 road edges (3.7 MB).
City-wide routes take 7-520 ms on this laptop. Map data (c) OpenStreetMap
contributors, ODbL.

## Flutter

The SDK is in `G:\SDKs\flutter` (stable 3.50.0). Web builds work now.
Android builds need the Android SDK (see the setup notes in the PRD).

```bash
cd app
G:\SDKs\flutter\bin\flutter run -d chrome
```

One app, three experiences chosen by the logged-in role:

| Role | Screens |
| --- | --- |
| Guest / citizen | Live alert map with road status, report form (photo, category, urgency, road impact, pin), my reports with status timeline and follow-ups, safe route, road vote card |
| Responder | Duty switch, mission card with photos and map, En route / On scene / Complete, reopen road, location sharing every 15 s |
| Dispatcher | Command center (dark): KPI strip, live feed, map, incident drawer (verify, reject, merge, priority, nearest units, assign, recall, resolve, road override), Units, Roads, Analytics with CSV export |

Set the server address in Settings (gear icon). For the defense, run the API on
the laptop and enter its hotspot address, e.g. `http://192.168.0.105:8000`.

## Progress

- [x] M0 repository, environment, folder layout, Flutter project
- [x] M1 models, validation, SQLite storage, JSON backup/restore, CSV export, seed data
- [x] M2 managers, rule triage, event broker, NumPy analytics, console menu
- [x] M3 Dhaka road graph and A* routing (road segments created from the graph)
- [x] M4 FastAPI (44 paths), WebSocket live feed, photo upload with metadata stripping
- [x] M5 Flutter app screens for all roles (web checked in the browser; Android not yet built)
- [x] M6 replay simulator, Docker + Caddy deployment, report, demo script, viva guide
  (Docker stack written but not yet run: Docker Desktop's engine did not start on this machine)

## Documents

| File | For |
| --- | --- |
| `docs/Midterm_Report.md` | Submission report in the brief's 10-section format |
| `docs/Demo_Script.md` | Defense demo, step by step, with fallbacks |
| `docs/Viva_Guide.md` | Where each concept lives, likely questions, practice changes |
| `docs/Deployment.md` | Laptop, Docker and VPS setup, Android build, troubleshooting |
| `docs/screenshots/` | Screens and a console transcript for the report |

## Demo replay

```bash
cd backend
.venv\Scripts\python -m simulator.replay --speed 20
```

Plays `data/scenarios/dhaka_monsoon_evening.json` (16 fictional reports over 17
minutes of scenario time) into the running server.
