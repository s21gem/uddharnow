"""The console application: one menu per role over UddharApp.

Every action is a small method. Errors the user can cause (UddharError) are
caught in one place, printed, and the menu carries on.
"""

from core.app import UddharApp
from core.constants import (
    CATEGORIES,
    REPORT_STATUSES,
    ROAD_IMPACTS,
    ROAD_STATUSES,
    TRAVEL_MODES,
    UNIT_STATUSES,
    UNIT_TYPES,
    URGENCY_LEVELS,
)
from core.exceptions import UddharError
from core.models import User
from core.paths import BACKUP_DIR, EXPORT_DIR, SEED_DIR
from core.constants import DESCRIPTION_MAX, DESCRIPTION_MIN
from core.validators import (
    clean_text,
    parse_float,
    parse_int,
    validate_contact,
    validate_name,
    validate_password,
)
from console.io import Cancelled, ask, ask_choice, ask_location, ask_yes_no, print_dict, print_table

REPORT_COLUMNS = [("ID", "id"), ("Category", "category"), ("Priority", "priority"),
                  ("Score", "priority_score"), ("Status", "status"), ("Area", "area"),
                  ("Created", lambda r: r.created_at[:16].replace("T", " ")),
                  ("Duplicate of", "duplicate_of_hint")]
INCIDENT_COLUMNS = [("ID", "id"), ("Category", "category"), ("Priority", "priority"),
                    ("Status", "status"), ("Reports", "report_count"), ("Unit", "assigned_unit_id")]
UNIT_COLUMNS = [("ID", "id"), ("Code", "unit_code"), ("Type", "unit_type"), ("Zone", "zone"),
                ("Status", "status"), ("On duty", "on_duty"), ("Incident", "current_incident_id")]
SEGMENT_COLUMNS = [("ID", "id"), ("Name", "name"), ("Status", "effective_status"),
                   ("Override", "override_status"), ("Incident", "linked_incident_id")]


class ConsoleApp:
    def __init__(self, app: UddharApp):
        self.app = app
        self.user: User | None = None
        self.device_id = "console"

    # ==================================================================
    # Main loop
    # ==================================================================
    def menu_for_role(self) -> list[tuple[str, callable]]:
        if self.user is None:
            return [("Log in", self.login), ("Register as a citizen", self.register),
                    ("Emergency report without login", self.guest_report),
                    ("Nearby alerts", self.nearby_alerts), ("Road status", self.road_status),
                    ("Safe route", self.safe_route)]
        if self.user.role == "CITIZEN":
            return [("New report", self.new_report), ("My reports", self.my_reports),
                    ("Report details", self.report_details), ("Nearby alerts", self.nearby_alerts),
                    ("Road status", self.road_status), ("Vote on a road", self.vote_road),
                    ("Safe route", self.safe_route), ("Log out", self.logout)]
        if self.user.role == "RESPONDER":
            return [("My mission", self.my_mission), ("Go on / off duty", self.toggle_duty),
                    ("Arrived on scene", self.arrived), ("Mission complete", self.complete),
                    ("Mark road reopened", self.reopen_road), ("Safe route", self.safe_route),
                    ("Log out", self.logout)]
        return [("Live feed", self.feed), ("Open incidents", self.list_incidents),
                ("Report details", self.report_details), ("Verify a report", self.verify),
                ("Reject a report", self.reject), ("Merge duplicate into incident", self.merge),
                ("Set incident priority", self.set_priority), ("Dispatch a unit", self.dispatch),
                ("Recall a unit", self.recall), ("Resolve an incident", self.resolve),
                ("Units", self.units_menu), ("Roads", self.roads_menu),
                ("Summary statistics", self.summary), ("Data tools", self.data_menu),
                ("Log out", self.logout)]

    def run(self) -> None:
        print("UddharNow - Report Fast. Rescue Faster. Travel Safer.")
        print("Type q at any prompt to cancel the current action.")
        while True:
            title = f"{self.user.name} ({self.user.role})" if self.user else "Guest"
            options = self.menu_for_role()
            print(f"\n=== {title} ===")
            for number, (label, _) in enumerate(options, start=1):
                print(f"  {number:2}. {label}")
            print("   0. Exit")
            choice = input("Choose: ").strip()
            if choice == "0":
                return
            if not choice.isdigit() or not 1 <= int(choice) <= len(options):
                print("Invalid choice, please enter a number from the menu.")
                continue
            self.app.roads.auto_reopen()
            self.safely(options[int(choice) - 1][1])

    @staticmethod
    def safely(action) -> None:
        try:
            action()
        except Cancelled:
            print("Cancelled.")
        except UddharError as exc:
            print(f"Error: {exc.message}")
        except (EOFError, KeyboardInterrupt):
            print("\nCancelled.")

    # ==================================================================
    # Accounts
    # ==================================================================
    def login(self) -> None:
        contact = ask("Phone or email", validate_contact)
        password = ask("Password")
        _, self.user = self.app.auth.login(contact, password)
        print(f"Welcome, {self.user.name}.")

    def register(self) -> None:
        name = ask("Full name", validate_name)
        contact = ask("Phone (01XXXXXXXXX) or email", validate_contact)
        password = ask("Password (8+ characters, letters and digits)", validate_password)
        self.user = self.app.auth.register(name, contact, password)
        print(f"Account {self.user.id} created. You are logged in.")

    def logout(self) -> None:
        self.user = None
        print("Logged out.")

    # ==================================================================
    # Citizen
    # ==================================================================
    def _report_form(self, guest: bool) -> None:
        category = ask_choice("Category", CATEGORIES)
        urgency = ask_choice("How urgent", URGENCY_LEVELS)
        impact = ask_choice("Effect on the road", ROAD_IMPACTS)
        description = ask("What is happening (10-500 characters)",
                          lambda s: clean_text(s, "description", DESCRIPTION_MIN, DESCRIPTION_MAX))
        lat, lng, area = ask_location()
        report = self.app.incidents.submit_report(
            None if guest else self.user, category, urgency, description, lat, lng,
            road_impact=impact, area=area, device_id=self.device_id if guest else None)
        print(f"Report {report.id} sent. Priority {report.priority} (score {report.priority_score}).")
        if report.duplicate_of_hint:
            print(f"Note: a similar report ({report.duplicate_of_hint}) is already open nearby.")

    def guest_report(self) -> None:
        self._report_form(guest=True)

    def new_report(self) -> None:
        self._report_form(guest=False)

    def my_reports(self) -> None:
        status = ask_choice("Filter by status (Enter for all)", REPORT_STATUSES, allow_blank=True)
        keyword = ask("Keyword (Enter for none)", allow_blank=True)
        print_table(self.app.incidents.my_reports(self.user, status=status, keyword=keyword), REPORT_COLUMNS)

    def report_details(self) -> None:
        report = self.app.incidents.get_report(self.user, ask("Report ID (e.g. REP-0001)", str.upper))
        print(f"\n{report.id}  {report.category}  {report.status}  priority {report.priority} "
              f"({report.priority_score})")
        print(f"  {report.description}")
        print(f"  Location: {report.area} ({report.lat}, {report.lng}); road impact {report.road_impact}")
        if report.incident_id:
            print(f"  Incident: {report.incident_id}")
        print("  Timeline:")
        for step in report.history:
            print(f"    {step['at'][:16].replace('T', ' ')}  {step['action']:18} {step['note']}")

    def nearby_alerts(self) -> None:
        lat, lng, _ = ask_location()
        radius = ask("Radius in km (Enter for 5)", lambda s: parse_float(s, "radius"), allow_blank=True) or 5
        rows = self.app.incidents.nearby_alerts(lat, lng, radius)
        print_table(rows, [("Incident", lambda r: r[0].id), ("Category", lambda r: r[0].category),
                           ("Priority", lambda r: r[0].priority), ("Status", lambda r: r[0].status),
                           ("Distance km", lambda r: f"{r[1] / 1000:.2f}")])

    def road_status(self) -> None:
        status = ask_choice("Show roads that are (Enter for all)", ROAD_STATUSES, allow_blank=True)
        print_table(self.app.roads.list_segments(status), SEGMENT_COLUMNS)

    def vote_road(self) -> None:
        self.road_status()
        segment_id = ask("Road segment ID (e.g. SEG-0001)", str.upper)
        choice = ask_choice("Can vehicles pass right now", ROAD_STATUSES)
        segment = self.app.roads.vote(self.user, segment_id, choice)
        print(f"Thanks. {segment.name} is now shown as {segment.effective_status}.")

    def safe_route(self) -> None:
        router = getattr(self.app, "router", None)
        if router is None:
            print("The Dhaka road graph is not loaded yet (see tools/extract_dhaka_graph.py).")
            return
        print("From:")
        lat1, lng1, _ = ask_location()
        print("To:")
        lat2, lng2, _ = ask_location()
        mode = ask_choice("Travel mode", TRAVEL_MODES)
        route = router.safe_route(lat1, lng1, lat2, lng2, mode, self.app.roads.blocked_edges())
        print(f"Route: {route.distance_m / 1000:.2f} km, about {route.minutes:.0f} min by {mode.lower()}.")
        if route.avoided:
            print(f"Avoids {route.avoided} blocked or slow road section(s); "
                  f"{route.extra_m / 1000:.2f} km longer than the direct way.")
        print("Via: " + " > ".join(route.street_names[:8]) + (" ..." if len(route.street_names) > 8 else ""))

    # ==================================================================
    # Responder
    # ==================================================================
    def my_mission(self) -> None:
        unit, incident, reports = self.app.units.my_mission(self.user)
        print(f"Unit {unit.unit_code} ({unit.unit_type}) - {unit.status}, on duty: {unit.on_duty}")
        if incident is None:
            print("No active mission.")
            return
        print(f"Mission {incident.id}: {incident.category}, priority {incident.priority}, "
              f"at ({incident.centroid_lat}, {incident.centroid_lng})")
        for report in reports:
            print(f"  - {report.description}")

    def toggle_duty(self) -> None:
        unit = self.app.units.my_unit(self.user)
        unit = self.app.units.set_duty(self.user, not unit.on_duty)
        print(f"Unit {unit.unit_code} is now {'on' if unit.on_duty else 'off'} duty.")

    def arrived(self) -> None:
        print(f"Status: {self.app.units.arrived(self.user).status}")

    def complete(self) -> None:
        incident = self.app.units.complete_mission(self.user)
        print(f"Incident {incident.id} resolved. Your unit is available again.")

    def reopen_road(self) -> None:
        self.road_status()
        segment = self.app.roads.reopen(self.user, ask("Road segment ID", str.upper))
        print(f"{segment.name} marked clear.")

    # ==================================================================
    # Dispatcher: incidents
    # ==================================================================
    def feed(self) -> None:
        status = ask_choice("Status (Enter for all open)", REPORT_STATUSES, allow_blank=True)
        category = ask_choice("Category (Enter for all)", CATEGORIES, allow_blank=True)
        keyword = ask("Search ID, area or text (Enter for none)", allow_blank=True)
        print_table(self.app.incidents.feed(self.user, status, category, keyword), REPORT_COLUMNS)

    def list_incidents(self) -> None:
        print_table(self.app.incidents.incidents(self.user), INCIDENT_COLUMNS)

    def verify(self) -> None:
        incident = self.app.incidents.verify(self.user, ask("Report ID to verify", str.upper))
        print(f"Verified. Incident {incident.id} opened with priority {incident.priority}.")

    def reject(self) -> None:
        report_id = ask("Report ID to reject", str.upper)
        reason = ask("Reason")
        self.app.incidents.reject(self.user, report_id, reason)
        print(f"{report_id} rejected.")

    def merge(self) -> None:
        report_id = ask("Duplicate report ID", str.upper)
        incident_id = ask("Merge into incident ID", str.upper)
        incident = self.app.incidents.merge(self.user, report_id, incident_id)
        print(f"{incident.id} now has {incident.report_count} reports.")

    def set_priority(self) -> None:
        incident_id = ask("Incident ID", str.upper)
        priority = ask_choice("New priority", URGENCY_LEVELS)
        self.app.incidents.set_priority(self.user, incident_id, priority)
        print("Priority updated.")

    def dispatch(self) -> None:
        incident_id = ask("Incident ID", str.upper)
        ranked = self.app.incidents.nearest_units(self.user, incident_id)
        if not ranked:
            print("No suitable unit is available right now.")
            return
        print_table(ranked, [("No.", lambda r: ranked.index(r) + 1), ("Unit", lambda r: r[0].unit_code),
                             ("Type", lambda r: r[0].unit_type), ("Zone", lambda r: r[0].zone),
                             ("Distance km", lambda r: f"{r[1] / 1000:.2f}")])
        choice = ask("Pick a number", lambda s: parse_int(s, "choice", 1, len(ranked)))
        unit = ranked[choice - 1][0]
        self.app.incidents.assign(self.user, incident_id, unit.id)
        print(f"Unit {unit.unit_code} dispatched to {incident_id}.")

    def recall(self) -> None:
        incident = self.app.incidents.recall(self.user, ask("Incident ID", str.upper))
        print(f"Unit recalled; {incident.id} is back to VERIFIED.")

    def resolve(self) -> None:
        incident = self.app.incidents.resolve(self.user, ask("Incident ID", str.upper))
        print(f"{incident.id} resolved.")

    def summary(self) -> None:
        data = self.app.incidents.summary(self.user)
        print_dict("Key figures", data["kpis"])
        for title in ("reports_by_category", "reports_by_status", "incidents_by_priority"):
            print(f"  {title.replace('_', ' ').capitalize()}:")
            for label, value in data[title].items():
                print(f"    {label:12} {value['count']:4}  {value['percent']:5.1f}%")
        print("  Response times (minutes):")
        for stage, stats in data["response_minutes"].items():
            if stats["count"]:
                print(f"    {stage:20} n={stats['count']:3} mean={stats['mean']:7} median={stats['median']:7} "
                      f"p90={stats['p90']:7}")

    # ==================================================================
    # Dispatcher: units, roads, data
    # ==================================================================
    def units_menu(self) -> None:
        action = ask_choice("Units", ["List", "Add", "Edit zone/contact", "Delete"])
        if action == "List":
            unit_type = ask_choice("Type (Enter for all)", UNIT_TYPES, allow_blank=True)
            status = ask_choice("Status (Enter for all)", UNIT_STATUSES, allow_blank=True)
            print_table(self.app.units.list_units(self.user, unit_type, status), UNIT_COLUMNS)
        elif action == "Add":
            code = ask("Unit code (e.g. F-05)", str.upper)
            unit_type = ask_choice("Type", UNIT_TYPES)
            lat, lng, area = ask_location()
            unit = self.app.units.add_unit(self.user, code, unit_type, lat, lng, zone=area)
            print(f"Unit {unit.unit_code} added as {unit.id}.")
        elif action == "Edit zone/contact":
            unit_id = ask("Unit ID (e.g. UNT-0001)", str.upper)
            zone = ask("New zone (Enter to keep)", allow_blank=True)
            contact = ask("New contact (Enter to keep)", validate_contact, allow_blank=True)
            changes = {k: v for k, v in (("zone", zone), ("contact", contact)) if v}
            print(f"Saved: {self.app.units.update_unit(self.user, unit_id, **changes)}")
        else:
            unit_id = ask("Unit ID to delete", str.upper)
            if ask_yes_no(f"Delete {unit_id}"):
                self.app.units.delete_unit(self.user, unit_id)
                print("Deleted.")

    def roads_menu(self) -> None:
        action = ask_choice("Roads", ["List", "Override status", "Clear override", "Reopen"])
        if action == "List":
            self.road_status()
            return
        segment_id = ask("Road segment ID", str.upper)
        if action == "Override status":
            segment = self.app.roads.override(self.user, segment_id, ask_choice("Status", ROAD_STATUSES))
        elif action == "Clear override":
            segment = self.app.roads.clear_override(self.user, segment_id)
        else:
            segment = self.app.roads.reopen(self.user, segment_id)
        print(f"{segment.name}: {segment.effective_status}")

    def data_menu(self) -> None:
        store = self.app.store
        action = ask_choice("Data", ["Record counts", "Back up to JSON", "Restore from JSON",
                                     "Export table to CSV", "Reload seed data"])
        if action == "Record counts":
            print_dict("Records", store.counts())
        elif action == "Back up to JSON":
            print(f"Backup written to {store.backup(BACKUP_DIR)}")
        elif action == "Restore from JSON":
            backups = sorted(BACKUP_DIR.glob("backup-*.json"))
            if not backups:
                print("No backups yet.")
                return
            chosen = ask_choice("Backup", [p.name for p in backups])
            if ask_yes_no("This replaces all current data. Continue"):
                print(f"Restored: {store.restore(BACKUP_DIR / chosen)}")
        elif action == "Export table to CSV":
            table = ask_choice("Table", list(store.tables))
            print(f"Exported to {store.export_table_csv(table, EXPORT_DIR / f'{table}.csv')}")
        else:
            if ask_yes_no("This replaces all current data with the seed files. Continue"):
                print(f"Loaded: {store.load_seed(SEED_DIR)}")
