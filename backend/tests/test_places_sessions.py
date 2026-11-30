from datetime import datetime, timedelta, timezone

import pytest

from core.app import UddharApp
from core.exceptions import AuthenticationError
from core.places import Place, PlaceIndex

from test_routing import build_graph, pos


def test_place_search_ranks_names_that_start_with_query():
    index = PlaceIndex([Place("Square Hospital", "hospital", 23.75, 90.38),
                        Place("Hospital Road", "street", 23.76, 90.39),
                        Place("Karwan Bazar", "area", 23.7509, 90.3935)])
    assert [p.name for p in index.search("hosp")][0] == "Hospital Road"
    assert index.search("kar baz")[0].name == "Karwan Bazar"
    assert index.search("   ") == []


def test_describe_uses_street_and_area():
    graph = build_graph()
    index = PlaceIndex.build(None, graph)
    label = index.describe(*pos(5), graph)
    assert "Road" in label and "Karwan Bazar" in label


def test_sessions_survive_a_restart(tmp_path):
    from core.paths import SEED_DIR
    with UddharApp(tmp_path / "s.db", seed_dir=SEED_DIR) as app:
        token, _ = app.auth.login("01811000002", "citizen123")
    with UddharApp(tmp_path / "s.db", seed_dir=SEED_DIR) as app:  # "restart"
        assert app.auth.user_for_token(token).id == "USR-0002"
        assert app.store.sessions.get(app.store.sessions.all()[0].id).id != token  # only a hash is stored
        app.auth.logout(token)
        with pytest.raises(AuthenticationError):
            app.auth.user_for_token(token)


def test_expired_session_is_refused(app):
    token, _ = app.auth.login("01811000002", "citizen123")
    later = datetime.now(timezone.utc) + timedelta(hours=13)
    with pytest.raises(AuthenticationError, match="expired"):
        app.auth.user_for_token(token, later)
