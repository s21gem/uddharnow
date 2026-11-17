import pytest

from core.models import Report, ResponseUnit, User
from storage import Store

# A point in Karwan Bazar, inside the Dhaka service area.
LAT, LNG = 23.7509, 90.3935


@pytest.fixture(autouse=True)
def fast_hashing(monkeypatch):
    """Real hashing uses 200,000 rounds; tests only need it to be correct, not slow."""
    from core import security
    monkeypatch.setattr(security, "PBKDF2_ITERATIONS", 1_000)


@pytest.fixture(autouse=True)
def no_metrics_file():
    """Tests must not write to the real data/metrics.csv."""
    from core.decorators import METRICS
    METRICS.enabled = False
    yield
    METRICS.enabled = True


@pytest.fixture
def app(tmp_path):
    from core.app import UddharApp
    from core.paths import SEED_DIR
    with UddharApp(tmp_path / "app.db", seed_dir=SEED_DIR) as a:
        yield a


@pytest.fixture
def store(tmp_path):
    with Store(tmp_path / "test.db") as s:
        yield s


@pytest.fixture
def report():
    return Report("FIRE", "HIGH", "Smoke from the third floor of a building", LAT, LNG,
                  road_impact="PARTIAL", reporter_id="USR-0002", area="Karwan Bazar")


@pytest.fixture
def unit():
    return ResponseUnit("F-01", "FIRE_ENGINE", LAT, LNG, zone="Karwan Bazar")


@pytest.fixture
def user():
    u = User("Rahim Uddin", "01811000002", "CITIZEN")
    u.set_password("citizen123")
    return u
