# UddharNow

**Smart Incident Reporting, Passable Road Navigation & Emergency Dispatch Platform for Dhaka.**

Citizens report fires, floods, accidents and roadblocks in under a minute. A dispatcher verifies each
report and sends the nearest suitable unit. The responder follows a route that avoids closed roads, and
everyone sees live alerts and which roads are clear, slow or blocked.

- **Live:** https://app.aiubrndc.org
- **Android app:** https://app.aiubrndc.org/downloads/UddharNow.apk
- **iPhone:** open the live site in Safari, then Share → Add to Home Screen

CSC 4162 Programming in Python, mid-term project (Fall 2026-27), Team 6.

![Dispatcher command center](docs/screenshots/05-command-center.jpg)

| Citizen map | Report form | Responder mission |
| --- | --- | --- |
| ![Citizen map](docs/screenshots/02-citizen-map.jpg) | ![Report form](docs/screenshots/04-report-form.jpg) | ![Responder mission](docs/screenshots/06-responder-mission.jpg) |

![Safe route with alternatives and directions](docs/screenshots/03-safe-route.jpg)

## Features

- Hazard reports from guests and citizens: category, urgency, road impact, description, pin, photo
  (hidden GPS data is removed from photos)
- Duplicate detection (same category within 150 m and 30 minutes) and an automatic 0-100 priority
  score with reasons
- Dispatcher command center: live feed, verify, reject, merge, priority, nearest suitable unit,
  assign, recall, resolve, road override
- Responder missions with slide-to-confirm arrival and completion
- Road status from reports, crowd votes and dispatcher overrides, with automatic reopening
- Safe routes anywhere in Dhaka by car, bus, rickshaw or on foot: A* search on the OpenStreetMap
  road network, up to two alternatives, rush-hour estimate and turn-by-turn directions
- Offline search of 1,600 places and every street name, in Bangla or English
- Statistics with NumPy: category and status breakdowns, response-time median, mean and 90th percentile
- SQLite storage, JSON seed / backup / restore, CSV export
- Real-time updates over WebSocket; a menu-driven Python console with the same features

## How it is built

| Folder | What it holds |
| --- | --- |
| `backend/core` | Models, validation, managers, rule-based triage, A* routing, place search, NumPy analytics (plain Python + NumPy) |
| `backend/storage` | SQLite repositories, JSON seed / backup / restore, CSV export |
| `backend/console` | Menu-driven console interface |
| `backend/api` | FastAPI server and WebSocket live feed for the app |
| `backend/simulator` | Replays a scenario of reports for demos |
| `backend/tools` | Seed-data generator and the one-time Dhaka map download |
| `backend/tests` | pytest suite |
| `app` | Flutter app for Android, iPhone and the web |
| `deploy` | Docker Compose and Caddy files |
| `docs` | Report, deployment guide, screenshots |

Main file: `backend/main.py`.

## Run it (Windows)

```bash
cd backend
py -3 -m venv .venv
.venv\Scripts\python -m pip install -r requirements-mid.txt
.venv\Scripts\python main.py            # console menu
.venv\Scripts\python main.py --api      # API server for the app (port 8000)
.venv\Scripts\python -m pytest          # tests
```

The first run builds `data/uddharnow.db` from the fictional sample data in `data/seed/`.

**Road network (one time).** Routing and place search need the Dhaka map files in `backend/data/graph/`.
Download them from OpenStreetMap with the tools environment (about 4 minutes):

```bash
cd backend
py -3 -m venv .venv-tools
.venv-tools\Scripts\python -m pip install -r requirements-tools.txt
.venv-tools\Scripts\python tools\extract_dhaka_graph.py
```

**Web app.** Build the Flutter app and serve it next to the API:

```bash
cd app
flutter build web --release
python -m http.server 5000 --directory build\web     # open http://localhost:5000
```

Server setup (laptop hotspot, Docker, VPS) and the Android build are described in
[docs/Deployment.md](docs/Deployment.md).

## Demo accounts (fictional test data, local use)

| Role | Contact | Password |
| --- | --- | --- |
| Dispatcher | 01711000001 | dispatch123 |
| Citizen | 01811000002 | citizen123 |
| Responder (unit F-01) | 01611000005 | responder123 |

## Credits

Map data © OpenStreetMap contributors (ODbL). Fonts: Bricolage Grotesque, Hind Siliguri and
IBM Plex Mono (SIL Open Font License).
