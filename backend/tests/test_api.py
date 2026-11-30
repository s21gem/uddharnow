"""API and live-feed tests with FastAPI's TestClient (no real network)."""

import io

import pytest
from fastapi.testclient import TestClient
from PIL import Image
from starlette.websockets import WebSocketDisconnect

from api.app import create_app
from api.settings import Settings
from core.app import UddharApp
from core.paths import SEED_DIR, UPLOAD_DIR

from test_routing import build_graph, pos

API = "/api/v1"


@pytest.fixture
def client(tmp_path):
    core = UddharApp(tmp_path / "api.db", seed_dir=SEED_DIR, graph=build_graph())
    app = create_app(core, Settings(load_graph=False, auto_reopen_seconds=3600))
    with TestClient(app) as test_client:
        yield test_client
    core.close()


def login(client, contact: str, password: str) -> dict:
    response = client.post(f"{API}/auth/login", json={"contact": contact, "password": password})
    assert response.status_code == 200, response.text
    return {"Authorization": f"Bearer {response.json()['token']}"}


@pytest.fixture
def boss(client):
    return login(client, "01711000001", "dispatch123")


@pytest.fixture
def citizen(client):
    return login(client, "01811000002", "citizen123")


def report_form(**changes) -> dict:
    lat, lng = pos(5)
    form = {"category": "FIRE", "urgency": "HIGH", "description": "Fire in a shop, people trapped inside",
            "lat": str(lat), "lng": str(lng), "road_impact": "NONE", "area": "Karwan Bazar"}
    form.update(changes)
    return form


def jpeg_with_exif() -> bytes:
    image = Image.new("RGB", (2000, 1500), "orange")
    exif = Image.Exif()
    exif[0x010F] = "PhoneMaker"  # camera make, should be stripped
    buffer = io.BytesIO()
    image.save(buffer, "JPEG", exif=exif.tobytes())
    return buffer.getvalue()


# basics
def test_health_and_meta(client):
    health = client.get(f"{API}/health").json()
    assert health["status"] == "ok" and health["road_graph"] is True
    meta = client.get(f"{API}/meta").json()
    assert "FIRE" in meta["categories"] and meta["areas"][0]["name"]


def test_register_login_and_errors(client):
    response = client.post(f"{API}/auth/register",
                           json={"name": "New Person", "contact": "01999000111", "password": "newpass123"})
    assert response.status_code == 201
    headers = {"Authorization": f"Bearer {response.json()['token']}"}
    assert client.get(f"{API}/auth/me", headers=headers).json()["role"] == "CITIZEN"

    duplicate = client.post(f"{API}/auth/register",
                            json={"name": "Again", "contact": "01999000111", "password": "newpass123"})
    assert duplicate.status_code == 409 and duplicate.json()["error"]["code"] == "DUPLICATE_ID"
    wrong = client.post(f"{API}/auth/login", json={"contact": "01999000111", "password": "nope12345"})
    assert wrong.status_code == 401
    assert client.get(f"{API}/auth/me").status_code == 401


def test_roles_are_enforced(client, citizen):
    assert client.get(f"{API}/feed", headers=citizen).status_code == 403
    assert client.get(f"{API}/analytics/export/users.csv", headers=citizen).status_code == 403
    assert client.get(f"{API}/feed").status_code == 401


# reports
def test_report_with_photo_strips_metadata(client, citizen):
    response = client.post(f"{API}/reports", data=report_form(), headers=citizen,
                           files={"photo": ("fire.jpg", jpeg_with_exif(), "image/jpeg")})
    assert response.status_code == 201, response.text
    report = response.json()
    assert report["priority"] in ("HIGH", "CRITICAL") and "device_id" not in report
    served = client.get(report["photo_url"])
    assert served.status_code == 200
    with Image.open(io.BytesIO(served.content)) as image:
        assert max(image.size) == 1280 and len(image.getexif()) == 0
    (UPLOAD_DIR / report["photo_url"].split("/")[-1]).unlink()


def test_bad_photo_and_bad_fields(client, citizen):
    fake = client.post(f"{API}/reports", data=report_form(), headers=citizen,
                       files={"photo": ("x.jpg", b"not an image", "image/jpeg")})
    assert fake.status_code == 422 and "photo" in fake.json()["error"]["message"]
    bad_lat = client.post(f"{API}/reports", data=report_form(lat="north"), headers=citizen)
    assert bad_lat.status_code == 422 and bad_lat.json()["error"]["code"] == "VALIDATION_ERROR"
    outside = client.post(f"{API}/reports", data=report_form(lat="22.35"), headers=citizen)
    assert "outside the Dhaka service area" in outside.json()["error"]["message"]


def test_guest_report_needs_device_id(client):
    assert client.post(f"{API}/reports", data=report_form()).status_code == 422
    ok = client.post(f"{API}/reports", data=report_form(), headers={"X-Device-Id": "phone-123"})
    assert ok.status_code == 201 and ok.json()["reporter_id"] is None


# dispatch flow
def test_dispatch_flow_end_to_end(client, boss, citizen):
    report = client.post(f"{API}/reports", data=report_form(), headers=citizen).json()
    assert report["id"] in [r["id"] for r in client.get(f"{API}/feed", headers=boss).json()]
    detail = client.get(f"{API}/reports/{report['id']}", headers=boss).json()
    assert detail["reporter"]["name"] == "Rahim Uddin"

    incident = client.post(f"{API}/reports/{report['id']}/verify", headers=boss).json()
    staff = client.post(f"{API}/auth/staff", headers=boss, json={
        "name": "Rescue Lead", "contact": "01999000222", "password": "rescue123", "role": "RESPONDER"}).json()
    lat, lng = pos(4)
    unit = client.post(f"{API}/units", headers=boss, json={
        "unit_code": "F-09", "unit_type": "FIRE_ENGINE", "lat": lat, "lng": lng, "user_id": staff["id"]}).json()
    nearest = client.get(f"{API}/incidents/{incident['id']}/nearest-units", headers=boss).json()
    assert nearest[0]["unit"]["unit_code"] == "F-09"

    assigned = client.post(f"{API}/incidents/{incident['id']}/assign", headers=boss, json={"unit_id": unit["id"]})
    assert assigned.json()["status"] == "DISPATCHED"

    responder = login(client, "01999000222", "rescue123")
    mission = client.get(f"{API}/units/me/mission", headers=responder).json()
    assert mission["incident"]["id"] == incident["id"]
    assert client.post(f"{API}/units/me/arrived", headers=responder).json()["status"] == "ON_SCENE"
    done = client.post(f"{API}/units/me/complete", headers=responder).json()
    assert done["status"] == "RESOLVED"
    timeline = client.get(f"{API}/reports/{report['id']}", headers=citizen).json()["history"]
    assert [step["action"] for step in timeline][-1] == "RESOLVED"


def test_blocked_report_changes_route(client, boss, citizen):
    before = client.post(f"{API}/routes/safe", json={
        "from_lat": pos(4)[0], "from_lng": pos(4)[1], "to_lat": pos(6)[0], "to_lng": pos(6)[1], "mode": "CAR"}).json()
    assert before["edge_keys"] == ["4-5", "5-6"]

    lat = pos(5)[0]
    lng = (pos(5)[1] + pos(6)[1]) / 2  # middle of road 5-6
    report = client.post(f"{API}/reports", headers=citizen,
                         data=report_form(category="FLOOD", road_impact="BLOCKED", lat=str(lat), lng=str(lng))).json()
    client.post(f"{API}/reports/{report['id']}/verify", headers=boss)
    roads = client.get(f"{API}/roads").json()
    assert roads["features"][0]["properties"]["status"] == "BLOCKED"

    after = client.post(f"{API}/routes/safe", json={
        "from_lat": pos(4)[0], "from_lng": pos(4)[1], "to_lat": pos(6)[0], "to_lng": pos(6)[1], "mode": "CAR"}).json()
    assert "5-6" not in after["edge_keys"] and after["avoided"] >= 1


def test_csv_export(client, boss):
    response = client.get(f"{API}/analytics/export/reports.csv", headers=boss)
    assert response.status_code == 200 and response.headers["content-type"].startswith("text/csv")
    assert client.get(f"{API}/analytics/kpis", headers=boss).json()["reports_total"] == 30
    # A browser download link carries the token in the query string instead of a header.
    token = boss["Authorization"].split()[1]
    assert client.get(f"{API}/analytics/export/units.csv?token={token}").status_code == 200
    assert client.get(f"{API}/analytics/export/units.csv?token=wrong").status_code == 401


# live feed
def test_live_feed_by_role(client, boss, citizen):
    boss_token = boss["Authorization"].split()[1]
    with client.websocket_connect(f"/ws/feed?token={boss_token}") as dispatcher_ws, \
            client.websocket_connect("/ws/feed") as guest_ws:
        assert dispatcher_ws.receive_json()["data"]["role"] == "DISPATCHER"
        assert guest_ws.receive_json()["data"]["role"] == "GUEST"

        report = client.post(f"{API}/reports", data=report_form(), headers=citizen).json()
        event = dispatcher_ws.receive_json()
        assert event["type"] == "report.created" and event["data"]["id"] == report["id"]

        client.post(f"{API}/reports/{report['id']}/verify", headers=boss)
        # The guest never sees the private report.created event; its first event is the public alert.
        assert guest_ws.receive_json()["type"] == "incident.created"

        guest_ws.send_text("ping")
        assert guest_ws.receive_json()["type"] == "pong"


def test_live_feed_rejects_bad_token(client):
    with pytest.raises(WebSocketDisconnect) as closed:
        with client.websocket_connect("/ws/feed?token=wrong") as ws:
            ws.receive_json()
    assert closed.value.code == 4401


def test_place_search_and_reverse(client):
    found = client.get(f"{API}/places/search", params={"q": "karwan"}).json()
    assert found[0]["name"] == "Karwan Bazar" and found[0]["kind"] == "area"
    label = client.get(f"{API}/places/reverse", params={"lat": pos(5)[0], "lng": pos(5)[1]}).json()["label"]
    assert "Karwan Bazar" in label
    assert client.get(f"{API}/places/search", params={"q": ""}).status_code == 422


def test_route_has_steps_and_alternatives(client):
    data = client.post(f"{API}/routes/safe", json={
        "from_lat": pos(1)[0], "from_lng": pos(1)[1], "to_lat": pos(9)[0], "to_lng": pos(9)[1],
        "mode": "CAR", "alternatives": 2}).json()
    assert data["steps"][0]["maneuver"] == "depart" and data["steps"][-1]["maneuver"] == "arrive"
    assert data["alternatives"] and data["alternatives"][0]["polyline"]


def test_guest_report_gets_a_place_name(client):
    form = report_form(area="")
    report = client.post(f"{API}/reports", data=form, headers={"X-Device-Id": "phone-9"}).json()
    assert "Karwan Bazar" in report["area"]


def test_serves_web_app_next_to_the_api(tmp_path):
    web = tmp_path / "web"
    web.mkdir()
    (web / "index.html").write_text("<title>UddharNow</title>")
    core = UddharApp(tmp_path / "web.db", seed_dir=SEED_DIR, graph=build_graph())
    app = create_app(core, Settings(load_graph=False, auto_reopen_seconds=3600, web_dir=str(web)))
    with TestClient(app) as client:
        assert "UddharNow" in client.get("/").text
        assert client.get(f"{API}/health").json()["status"] == "ok"   # the API still wins
    core.close()


def test_release_files_are_not_cached(tmp_path):
    web = tmp_path / "web"
    (web / "downloads").mkdir(parents=True)
    (web / "index.html").write_text("<title>UddharNow</title>")
    (web / "downloads" / "UddharNow.apk").write_bytes(b"apk")
    (web / "favicon.png").write_bytes(b"png")
    core = UddharApp(tmp_path / "cache.db", seed_dir=SEED_DIR, graph=build_graph())
    app = create_app(core, Settings(load_graph=False, auto_reopen_seconds=3600, web_dir=str(web)))
    with TestClient(app) as client:
        assert client.get("/").headers["cache-control"] == "no-cache"
        assert client.get("/downloads/UddharNow.apk").headers["cache-control"] == "no-cache"
        assert "cache-control" not in client.get("/favicon.png").headers
    core.close()
