"""Drive the console with scripted keyboard input."""

import builtins

import pytest

from console.menu import ConsoleApp


def run_console(app, monkeypatch, capsys, answers: list[str]) -> str:
    feed = iter(answers)
    monkeypatch.setattr(builtins, "input", lambda prompt="": next(feed))
    ConsoleApp(app).run()
    return capsys.readouterr().out


def test_dispatcher_session(app, monkeypatch, capsys):
    out = run_console(app, monkeypatch, capsys, [
        "1", "01711000001", "dispatch123",        # log in as dispatcher
        "13",                                     # summary statistics
        "99",                                     # invalid menu choice
        "4", "REP-9999",                          # verify a report that does not exist
        "15",                                     # log out
        "0",
    ])
    assert "Welcome, Nusrat Jahan." in out
    assert "active_incidents" in out
    assert "Invalid choice" in out
    assert "no record with ID REP-9999" in out


def test_guest_report_with_typing_mistakes(app, monkeypatch, capsys):
    out = run_console(app, monkeypatch, capsys, [
        "3",                                      # emergency report without login
        "volcano", "1",                           # bad category, then FIRE
        "4",                                      # CRITICAL
        "3",                                      # road BLOCKED
        "short",                                  # too short: asked again
        "Fire in a shop row, flames spreading",
        "16", "40.0", "90.39",                    # typed coordinates outside Dhaka
        "0",
    ])
    assert "enter a number from 1 to" in out
    assert "at least 10 characters" in out
    assert "outside the Dhaka service area" in out


def test_guest_report_success(app, monkeypatch, capsys):
    before = app.store.reports.count()
    out = run_console(app, monkeypatch, capsys, [
        "3", "1", "3", "1",
        "Smoke coming out of a shop near the bus stop",
        "9",                                      # Karwan Bazar
        "0",
    ])
    assert "Report REP-" in out and app.store.reports.count() == before + 1


def test_cancel_with_q(app, monkeypatch, capsys):
    out = run_console(app, monkeypatch, capsys, ["1", "q", "0"])
    assert "Cancelled." in out


@pytest.mark.parametrize("choice", ["6"])
def test_safe_route_without_graph(app, monkeypatch, capsys, choice):
    out = run_console(app, monkeypatch, capsys, [choice, "0"])
    assert "road graph is not loaded" in out
