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

## Progress

- [x] M0 repository, environment, folder layout, Flutter project
- [x] M1 models, validation, SQLite storage, JSON backup/restore, CSV export, seed data
- [x] M2 managers, rule triage, event broker, NumPy analytics, console menu
- [x] M3 Dhaka road graph and A* routing (road segments created from the graph)
- [ ] M4 FastAPI and WebSocket feed
- [ ] M5 Flutter app screens
- [ ] M6 deployment, report, demo
