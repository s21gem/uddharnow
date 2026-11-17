# Seed data

Fictional sample data that builds `data/uddharnow.db` on first run.
Regenerate with `python tools/make_seed.py` (same output every time).

All names, phone numbers and events are invented. Area positions are
approximate centres of real Dhaka neighbourhoods.

| File | Records |
| --- | --- |
| users.json | 6 (1 dispatcher, 3 citizens, 2 responders) |
| reports.json | 30 (8 guest reports, 2 merged duplicates) |
| incidents.json | 19 |
| units.json | 12 |
| road_segments.json | 0 (filled once the Dhaka road graph exists, milestone M3) |
| road_votes.json | 0 |

## Demo logins (test values only)

| Role | Contact | Password |
| --- | --- | --- |
| Dispatcher | 01711000001 | dispatch123 |
| Citizen | 01811000002, farhana@example.com, 01911000004 | citizen123 |
| Responder (unit F-01) | 01611000005 | responder123 |
| Responder (unit A-01) | 01511000006 | responder123 |

Priorities in the seed are set to the reported urgency. The rule-based
triage engine (milestone M2) will recompute them.
