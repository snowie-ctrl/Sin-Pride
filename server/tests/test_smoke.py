"""prideSmoke's own guard rails (its steps run only on plutus, against real MySQL)."""
import pytest

from conftest import loadModule


@pytest.fixture
def smoke():
    return loadModule("prideSmoke")


@pytest.mark.parametrize("name", ["pride", "prideDB", "pride_smoke; DROP", "", None, "gluttony_smoke`"])
def test_onlyAScratchDatabaseNamedSmokeIsAccepted(smoke, name):
    with pytest.raises(ValueError, match="smoke"):
        smoke.scratchConnections(name, lambda n: None)


def test_everyConnectionIsSwitchedToTheScratchDatabase(smoke):
    used = []

    class Cur:
        def execute(self, sql):
            used.append(sql)

        def close(self):
            pass

    class Conn:
        def cursor(self):
            return Cur()

    connect = smoke.scratchConnections("pride_Smoke", lambda n: Conn())
    connect("pride")
    assert used == ["USE `pride_Smoke`"]


def test_theRunStopsAtTheFirstFailureAndSaysWhich(smoke, monkeypatch):
    ran, printed = [], []

    def passing(client, state):
        ran.append("one")
        return "fine"

    def failing(client, state):
        ran.append("two")
        raise smoke.SmokeFailed("broke")

    def never(client, state):
        ran.append("three")
        return "?"

    monkeypatch.setattr(smoke, "steps", lambda: [("one", passing), ("two", failing), ("three", never)])
    assert smoke.runSteps(object(), out=printed.append) is False
    assert ran == ["one", "two"]
    assert printed == ["PASS one: fine", "FAIL two: broke"]


def test_anUnexpectedErrorIsAFailLineToo(smoke, monkeypatch):
    printed = []

    def boom(client, state):
        raise KeyError("data")

    monkeypatch.setattr(smoke, "steps", lambda: [("one", boom)])
    assert smoke.runSteps(object(), out=printed.append) is False
    assert printed == ["FAIL one: KeyError: 'data'"]


def test_theStepsAreTheOnesTheReadmeLists(smoke):
    assert [name for name, _ in smoke.steps()] == smoke.STEP_NAMES == [
        "timezone", "seed", "signup", "tokens", "catalog", "program", "today", "log", "crown", "list", "edit",
        "records", "accept", "delete", "hidden", "own", "ramp", "rampStep", "setDays", "todayDays", "dayGone",
        "stranger", "signout"]


def test_theReadmeListsEveryStep(smoke):
    import pathlib
    readme = (pathlib.Path(__file__).resolve().parent.parent / "README.md").read_text(encoding="utf-8")
    assert f"runs {len(smoke.STEP_NAMES)} steps" in readme
    listed = readme.split(f"runs {len(smoke.STEP_NAMES)} steps against a real MySQL scratch database: ")[1]
    listed = " ".join(listed.split("\n\n")[0].split()).rstrip(".")
    assert listed.split(", ") == smoke.STEP_NAMES


def test_theSmokeBatchPassesTheImportChecks(smoke):
    # The same check the admin route runs, so a seed refusal on plutus can only mean the database, not the batch.
    catalog = loadModule("prideCatalog")
    batch = smoke.batch()
    assert batch["source"] == "smoke" and len(batch["exercises"]) == 11
    assert catalog.batchProblem(batch) is None
    assert catalog.batchProblem(smoke.batch(leaveOut={"Smoke_Press"})) is None


def test_hidingTheSecondBatchsOneExerciseStaysUnderTheGuard(smoke):
    catalog = loadModule("prideCatalog")
    assert 1 <= catalog.HIDE_GUARD * len(smoke.batch()["exercises"])


def test_mainRefusesARealDatabaseBeforeTouchingAnything(smoke):
    with pytest.raises(ValueError, match="smoke"):
        smoke.main(["--database", "pride"])


def test_theTimeZoneStepAcceptsTheClockAsBytes(smoke, monkeypatch):
    from contextlib import contextmanager
    from fakes import FakeCursor

    @contextmanager
    def database():
        yield None, FakeCursor(fetchone=[{"tz": b"+00:00", "drift": 0}])

    monkeypatch.setattr(smoke.session, "database", database)
    name, step = smoke.steps()[0]
    assert name == "timezone"
    assert "+00:00" in step(None, {})
