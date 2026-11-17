# UddharNow — Smart Incident Reporting, Passable-Road Navigation and Emergency Dispatch

**CSC 4162 Programming in Python — Mid-term Project Report, Fall 2026–27**

| | |
| --- | --- |
| Group | _(group number)_ |
| Members | _(name — ID — role)_ <br> _(name — ID — role)_ <br> _(name — ID — role)_ |
| Project type | Hybrid application (interface + persistent records + calculations) |
| Domain | Public services and civic engagement — local issue reporting |
| Source code | `backend/` (Python), `app/` (Flutter client), main file `backend/main.py` |

---

## 1. Problem statement, objectives and intended users

**Problem.** During fires, monsoon waterlogging, road accidents and roadblocks in Dhaka, reports reach responders late, many people report the same event separately, and dispatchers have no single picture of incidents, available units and closed roads. Commuters who are not near an incident learn that a road is blocked only when they are stuck in it.

**Objectives.**

1. Let anyone file a hazard report (category, urgency, road impact, description, location, optional photo) in under a minute, with or without an account.
2. Give a dispatcher one screen to verify reports, merge duplicates, set priority, send the nearest suitable unit and track it to resolution.
3. Show which roads are clear, partly passable or blocked, and compute a route that avoids blocked roads for the chosen travel mode.
4. Keep every record after the program closes, and recover from missing or damaged data files.
5. Summarise activity with useful statistics (counts, percentages, response-time median and 90th percentile).

**Intended users.** Citizens and commuters (report, track, plan a route), dispatchers (triage and dispatch), and response units such as fire engines, ambulances and volunteer teams (receive and complete missions).

All people, phone numbers and events in the sample data are fictional (see *Responsible use* in the brief).

## 2. Feature list

| # | Operation | Where |
| --- | --- | --- |
| 1 | Register, log in (with lockout after 5 wrong passwords), log out | `AuthManager` |
| 2 | Submit a report as a guest or citizen; duplicate hint for the same category within 150 m and 30 min | `IncidentManager.submit_report`, `find_similar` |
| 3 | Automatic priority score 0–100 with reasons | `RuleTriageEngine.assess` |
| 4 | View, search and filter own reports; full status timeline | `my_reports`, `get_report` |
| 5 | Dispatcher feed sorted by priority; verify, reject with reason, merge duplicates, override priority | `feed`, `verify`, `reject`, `merge`, `set_priority` |
| 6 | Nearest available suitable units; assign, recall, resolve | `nearest_units`, `assign`, `recall`, `resolve` |
| 7 | Responder: duty on/off, mission, arrived, complete | `UnitManager` |
| 8 | Unit roster: add, list, update, delete (unique codes, busy units protected) | `UnitManager` |
| 9 | Road status from reports, crowd votes (3 needed) and dispatcher override; automatic reopening | `RoadManager` |
| 10 | Safe route anywhere in Dhaka by car, bus, rickshaw or walking | `SafeRouter.safe_route` |
| 11 | Statistics: key figures, breakdowns, response times | `IncidentManager.summary`, `analytics.py` |
| 12 | Save/load: SQLite database, JSON backup and restore, CSV export, seed data | `Store`, `json_io.py`, `csv_export.py` |

The brief asks for at least five meaningful operations (FR-2); the console alone offers more than twenty.

## 3. Application workflow and design

```text
 Flutter app (phone / web)          Console (main.py)
            |  HTTP + WebSocket              |  direct calls
            v                                v
      FastAPI adapter (no rules)  -->  UddharApp
                                         |-- AuthManager, IncidentManager, UnitManager, RoadManager
                                         |-- RuleTriageEngine (strategy), SafeRouter (A*), EventBroker
                                         |-- analytics.py (NumPy), validators.py
                                         v
                                   Store -> SqliteRepository (one per table)
                                         -> json_io.py (seed, backup, restore), csv_export.py
```

**Main workflow.** A citizen submits a report → the core validates it, looks for similar open reports nearby and scores it → the dispatcher verifies it, which opens an incident and marks the road if the report said it is blocked → the dispatcher assigns the nearest suitable unit → the responder marks arrival and completion → the incident, its reports and the unit are updated together → roads reopen automatically 30 minutes after resolution if nobody votes otherwise.

**Report status rules** (stored as a dictionary, `TRANSITIONS` in `core/constants.py`):

```text
SUBMITTED  -> VERIFIED or REJECTED
VERIFIED   -> DISPATCHED, RESOLVED or REJECTED
DISPATCHED -> RESOLVED, or back to VERIFIED when the unit is recalled
RESOLVED, REJECTED: final
```

**Design choice.** All rules live in `backend/core` and `backend/storage`, which use only the standard library and NumPy. The console and the API call the same code, so the marked logic is identical whichever interface is shown.

## 4. Python concepts used

| Concept | Evidence in the code |
| --- | --- |
| Variables and data types | `str` IDs (`REP-0001`), `float` coordinates, `int` counters, `bool` `on_duty`, `None` for a guest reporter, ISO date strings (`core/models.py`) |
| Operators | Weighted score `0.4*U + 0.3*K + 0.2*R + 0.1*D` (`rule_engine.py`); percentages and distances (`analytics.py`); bounding-box comparisons (`geo.in_bbox`) |
| Conditionals | Score to priority band (`priority_band`), legal status moves, role checks, vote majority with tie-break (`RoadManager.crowd_status`) |
| Loops | Console menu `while` loop (`console/menu.py`); `for` loops over records for search and filter; the A* search loop (`router.py`); replay generator |
| Functions | 265 functions and methods; small pure functions such as `clean_text`, `validate_coords`, `haversine_m`, `summary_stats`, `save_json` |
| Decorators | `@require_role("DISPATCHER")` guards manager methods; `@profile_stage("safe_route")` times them into `metrics.csv` (`core/decorators.py`) |
| Generators | `scenario_events()` yields one timed event at a time (`simulator/replay.py`) |
| Modules and packages | `core`, `core.managers`, `core.triage`, `core.routing`, `storage`, `console`, `api` |

## 5. Data structures

| Structure | Where and why |
| --- | --- |
| **List** | Reports returned by a search; a report's `history` (list of dicts); an incident's `report_ids`; a route's `polyline`; the A* priority queue (a list managed by `heapq`) |
| **Tuple** | Fixed value sets that must not change: `CATEGORIES`, `URGENCY_LEVELS`, `REPORT_STATUSES`, `UNIT_TYPES`, `TRAVEL_MODES`; `(lat, lng)` pairs; `SERVICE_BBOX`; `(status, mode)` keys of the route cost table; `TriageResult` (a named tuple) |
| **Set** | Used contacts and unit codes to stop duplicates (`AuthManager._used_contacts`, `UnitManager.add_unit`); `finished` nodes in A*; IDs seen while loading a backup, to reject duplicates |
| **Dictionary** | `TRANSITIONS` (status → allowed next statuses); `UNITS_FOR` (category → suitable unit types); `KEYWORDS` (danger word → points); `COST_MULTIPLIER`; the repository table registry `Store.tables`; every record's `to_dict()` form |

## 6. Object-oriented design

| Class | Key attributes | Key methods |
| --- | --- | --- |
| `Entity` (base) | `id`, `created_at`, `FIELDS` | `to_dict`, `from_dict` (class method), `__eq__` |
| `User(Entity)` | `name`, `contact`, `role`, `password_hash`, `salt` | `set_password`, `check_password`, `record_failed_login`, `is_locked`, `public_dict` |
| `Report(Entity)` | `category`, `reported_urgency`, `road_impact`, `description`, `lat`, `lng`, `status`, `priority_score`, `history` | `change_status`, `set_priority`, `add_history`; properties `is_open`, `location`, `grid_cell` |
| `Incident(Entity)` | `report_ids`, `priority`, `status`, `centroid_lat/lng`, `assigned_unit_id` | `add_report`, `recompute_centroid`, `change_status` |
| `ResponseUnit(Entity)` | `unit_code`, `unit_type`, `status`, `on_duty`, `current_incident_id` | `assign`, `arrive`, `release`, `set_duty`, `move_to` |
| `RoadSegment(Entity)` | `name`, `polyline`, `edge_ids`, `status`, `override_status` | `set_status`, `set_override`, `reopen`; property `effective_status` |
| `RoadVote(Entity)` | `segment_id`, `user_id`, `vote` | — |
| `Repository` (abstract) → `SqliteRepository` | `table`, `model`, `index_columns` | `add`, `get`, `update`, `delete`, `find`, `count`, `replace_all`, `next_id` |
| `BaseTriageEngine` (abstract) → `RuleTriageEngine` | `name` | `assess` |
| Managers: `AuthManager`, `IncidentManager`, `UnitManager`, `RoadManager` | the `Store`, the `EventBroker` | the operations in section 2 |
| `Store`, `Database`, `EventBroker`, `RoadGraph`, `SafeRouter`, `UddharApp` | — | coordination, storage, events, routing |

**Inheritance:** six entity classes share `Entity`. **Abstraction and polymorphism:** managers depend on the abstract `Repository` and `BaseTriageEngine`; the final term adds `PostgresRepository` and a model-based triage engine without changing the managers. **Encapsulation:** each class protects its own rules, for example `ResponseUnit.assign` refuses a unit that is not available.

## 7. File handling and exception handling

**Files.**

| File | Format | Purpose |
| --- | --- | --- |
| `data/seed/*.json` | JSON | Sample data; builds the database on first run |
| `data/uddharnow.db` | SQLite | Working database (`sqlite3`, standard library) |
| `data/backups/backup-YYYYMMDD-HHMMSS.json` | JSON | Full backup of every table; restore rebuilds the database |
| `data/exports/<table>.csv` | CSV | Export for Excel, without password fields |
| `data/metrics.csv` | CSV | Timing log written by `@profile_stage` |

`save_json` writes to a temporary file and then renames it, keeping the previous version as `.bak`, so a crash never leaves half a file. `load_json` returns an empty default for a missing file and falls back to the `.bak` copy for an empty or damaged one. `Store.restore` validates every record before changing anything.

**Exceptions.** One custom hierarchy (`core/exceptions.py`): `UddharError` → `ValidationError`, `DuplicateIdError`, `RecordNotFoundError`, `InvalidTransitionError`, `AuthenticationError`, `PermissionDeniedError`, `StorageError`, `NoRouteError`.

| Case from the brief | How it is handled |
| --- | --- |
| Invalid menu choice | "Invalid choice, please enter a number from the menu." and the menu repeats |
| Non-numeric input | `parse_float` / `parse_int` raise `ValidationError`; `ask()` asks again |
| Out-of-range value | Coordinates outside Dhaka, description shorter than 10 characters, unknown category |
| Duplicate identifier | Contact and unit-code sets; `sqlite3.IntegrityError` becomes `DuplicateIdError` |
| Record not found | `RecordNotFoundError` with the missing ID |
| File error | Missing or damaged JSON falls back as above; database errors become `StorageError` |

The console catches every `UddharError` in one place (`ConsoleApp.safely`), prints its message and returns to the menu (FR-7).

## 8. Library and module use

| Library | Use | Why it is needed |
| --- | --- | --- |
| **NumPy** (approved) | `analytics.py`: vectorised haversine distance from an incident to every unit or every road junction; `argsort` ranking; mean, median, min, max, standard deviation and 90th percentile of response times; category percentages with `np.unique` | One array operation replaces a loop over thousands of points; finding the nearest of 45,106 road junctions takes a single pass |
| `sqlite3`, `json`, `csv`, `heapq`, `hashlib`, `secrets`, `abc`, `datetime` (standard library) | Storage, files, A* priority queue, password hashing, sessions, abstract classes, timestamps | Allowed by the brief |
| FastAPI, Uvicorn, Pydantic, Pillow (needs approval) | Only the API layer for the mobile and web app; Pillow strips GPS data from photos | Not used by the marked core; the console meets every requirement without them |
| OSMnx (offline tool only) | `tools/extract_dhaka_graph.py` downloads the Dhaka road network once | The core reads the saved file with `gzip` and `json`; our own A* does the routing |

## 9. Screenshots and sample input/output

| Screen | File |
| --- | --- |
| Citizen home: live alerts and road status (phone) | `docs/screenshots/01-citizen-home-mobile.jpg` |
| Login with emergency report without login | `docs/screenshots/02-login.jpg` |
| Report form (phone) | `docs/screenshots/03-report-form.jpg` |
| Report timeline with triage reasons | `docs/screenshots/04-report-timeline.jpg` |
| Responder mission | `docs/screenshots/08-responder-mission.jpg` |
| Dispatcher command center | `docs/screenshots/05-command-center.jpg` |
| Incident drawer with nearest units | `docs/screenshots/06-incident-drawer.jpg` |
| After dispatch | `docs/screenshots/07-unit-dispatched.jpg` |
| Analytics | `docs/screenshots/09-analytics.jpg` |
| Console session | `docs/screenshots/console-transcript.txt` |

**Sample console session** (typed input in brackets):

```text
=== Guest ===
Choose: [3]                          Emergency report without login
Category: [volcano]   enter a number from 1 to 7
Category: [1]                        FIRE
How urgent: [4]                      CRITICAL
Effect on the road: [2]              PARTIAL
What is happening: [short]   description: must be at least 10 characters
What is happening: [Fire in a shop row near the bus stand, people trapped]
Location: [9]                        Karwan Bazar
Report REP-0031 sent. Priority CRITICAL (score 80.0).

Phone or email: [01711000001]  Password: [wrong-pass1]
Error: Wrong contact or password

=== Nusrat Jahan (DISPATCHER) ===
Report ID to verify: [REP-0031]
Verified. Incident INC-0020 opened with priority CRITICAL.
Incident ID: [INC-0020]
  No.  Unit  Type         Zone             Distance km
  1    F-02  FIRE_ENGINE  Tejgaon          1.49
  2    F-03  FIRE_ENGINE  Motijheel        3.16
  3    F-01  FIRE_ENGINE  Mirpur 10        6.58
  4    F-04  FIRE_ENGINE  Uttara Sector 7  13.60
Pick a number: [1]
Unit F-02 dispatched to INC-0020.
Choose: [abc]   Invalid choice, please enter a number from the menu.
Report ID: [REP-9999]   Error: reports: no record with ID REP-9999
```

**Statistics output** on the sample data (30 reports): accidents 36.7 %, floods 23.3 %, fires 16.7 %; median report-to-verify time 10.2 minutes; median report-to-resolve time 150 minutes.

**Testing.** 112 automated tests (`pytest`) cover validators, models, storage recovery, managers, routing, the console (scripted input), the API and the replay simulator.

## 10. Limitations, societal benefit and future work

**Limitations.**

- The priority score is a rule-based estimate; the weights and keyword points are our choice, not learned from data.
- Road speeds per road type are estimates; walking and rickshaw routes use the drivable road network only.
- Login sessions are kept in memory, so a server restart logs users out.
- Units are simulated; there is no link to Fire Service or hospital systems.
- Map tiles need internet.

**Societal benefit.** Faster, de-duplicated reports help responders reach the right place sooner; commuters can avoid flooded or blocked roads instead of adding to the jam; the records show where and when hazards cluster, which helps planning.

**Future work (final term).** Replace the rule-based score with a model that reads the text and the photo; group duplicate reports automatically with spatio-temporal clustering; learn travel times; optimise unit assignment across many incidents; forecast busy hours; move storage to PostgreSQL with PostGIS on our server.
