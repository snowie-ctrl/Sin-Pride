"""server/liveCheck.py run against the stub (served on a free local port), so its steps are known to match
docs/api.md's shapes before it meets plutus."""
import importlib.util
import threading
from http.server import BaseHTTPRequestHandler, HTTPServer
from pathlib import Path

import pytest
from werkzeug.serving import make_server

import stub_server as stub

LIVE = Path(__file__).resolve().parents[3] / "server" / "liveCheck.py"
STEPS = ["ping", "sign-in", "catalog", "profile", "sweep", "starters", "today", "draft", "log", "history", "edit",
         "devices", "cleanup", "signout"]


@pytest.fixture
def live():
    spec = importlib.util.spec_from_file_location("liveCheck", LIVE)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


@pytest.fixture
def base(monkeypatch):
    for name in ("STUB_NEW_DEVICE", "STUB_CATALOG_DOWN", "STUB_PICTURES_FAIL", "STUB_SLOW", "STUB_SEED", "STUB_INTRO",
                 "STUB_TODAY"):
        monkeypatch.delenv(name, raising=False)
    monkeypatch.setenv("STUB_SNAPSHOT", str(stub.HERE / "fixture"))   # never the git-ignored snapshot
    stub.reset()
    server = make_server("127.0.0.1", 0, stub.app)
    thread = threading.Thread(target=server.serve_forever, daemon=True)
    thread.start()
    yield f"http://127.0.0.1:{server.server_port}{stub.API}"
    server.shutdown()


def run(live, base, *extra, password="stub-password", username="stub", env=None):
    lines = []
    code = live.main(["--base", base, "--username", username, "--min-exercises", "5", "--any-username", *extra],
                     out=lines.append, env={"PRIDE_CHECK_PASSWORD": password, **(env or {})})
    return code, lines


def names(lines):
    return [line.split(":")[0][5:] for line in lines]


def test_everyStepPassesAgainstTheStub(live, base):
    code, lines = run(live, base)
    assert code == 0, lines
    assert all(line.startswith("PASS") for line in lines)
    assert names(lines) == STEPS


def test_theAccountHoldsNothingAfterwards(live, base):
    assert run(live, base)[0] == 0
    who = stub.state["people"][stub.UID]
    assert who["programs"] == {} and who["workouts"] == []


def test_signingUpMakesTheThrowawayAccountAndPasses(live, base):
    code, lines = run(live, base, "--sign-up", username="claude-check", env={"PRIDE_CHECK_KEY": "stub-key"})
    assert code == 0, lines
    assert names(lines) == STEPS


def test_aWrongPasswordFailsAtSignInAndPrintsNoSecret(live, base):
    code, lines = run(live, base, password="not-it-at-all")
    assert code == 1 and lines[-1].startswith("FAIL sign-in")
    assert not any("not-it-at-all" in line for line in lines)


def test_aRerunAfterAFailureStartsClean(live, base, monkeypatch):
    # The first run fails at history; cleanup must still remove what it made, so the second run passes and its
    # sweep finds nothing.
    original = live.Server.get

    def broken(self, path, **kw):
        if path.startswith("/records"):
            raise live.CheckFailed("forced")
        return original(self, path, **kw)

    monkeypatch.setattr(live.Server, "get", broken)
    code, lines = run(live, base)
    assert code == 1 and lines[-1].startswith("FAIL history")
    who = stub.state["people"][stub.UID]
    assert who["programs"] == {} and who["workouts"] == []
    monkeypatch.setattr(live.Server, "get", original)
    code, lines = run(live, base)
    assert code == 0, lines
    assert "PASS sweep: removed 0" in lines


def test_theSweepRemovesWhatAnEarlierRunLeft(live, base):
    stub.reset()
    who = stub.state["people"][stub.UID]
    stub.addProgram(who, "left behind")
    code, lines = run(live, base)
    assert code == 0, lines
    assert "PASS sweep: removed 1" in lines


def test_whenTheSuggestedStartersExercisesAreAllMissingItMakesASmallProgramItself(live, base, monkeypatch):
    # The fixture's catalog does hold part of Foundations (see the test for the stub's own starters), so the fallback is forced here.
    original = stub.filled

    def empty(who, starter):
        plan = original(who, starter)
        return {**plan, "routines": [{**r, "items": []} for r in plan["routines"]]}

    monkeypatch.setattr(stub, "filled", empty)
    code, lines = run(live, base)
    assert code == 0, lines
    assert any(line.startswith("PASS starters: ") and "did not adopt a starter" in line for line in lines)
    code, lines = run(live, base, "--min-exercises", "800")
    assert code == 1 and lines[-1].startswith("FAIL catalog")


def test_outsideAgainstTheStubPasses(live, base):
    # The stub does what the real host does for these: Flask answers 404 for /api/pride-admin/state and for /, and
    # the guard answers 401 to /catalog without a token. So --outside passes, as a step before signout.
    code, lines = run(live, base, "--outside")
    assert code == 0, lines
    assert names(lines) == STEPS[:-1] + ["outside", "signout"]


def test_aBaseThatIsNotPridesIsRefusedBeforeAnyRequest(live):
    lines = []
    assert live.main(["--base", "http://127.0.0.1:1/api/gluttony", "--username", "x"], out=lines.append,
                     env={"PRIDE_CHECK_PASSWORD": "x"}) == 2
    assert "api/pride" in lines[-1]


def test_aUsernameThatIsNotTheChecksIsRefusedBeforeAnyRequest(live):
    lines = []
    assert live.main(["--base", "http://127.0.0.1:1/api/pride", "--username", "owner"], out=lines.append,
                     env={"PRIDE_CHECK_PASSWORD": "long-enough"}) == 2
    assert "claude-check" in lines[-1]


def test_aRedirectIsAFailAndTheTokenIsNotSentOnward(live):
    seen = []

    class Target(BaseHTTPRequestHandler):
        def do_GET(self):
            seen.append(self.headers.get("X-Session-Token"))
            self.send_response(404)
            self.end_headers()

        def log_message(self, *a):
            pass

    target = HTTPServer(("127.0.0.1", 0), Target)

    class Mover(BaseHTTPRequestHandler):
        def do_GET(self):
            self.send_response(302)
            self.send_header("Location", f"http://127.0.0.1:{target.server_port}/elsewhere")
            self.end_headers()

        def log_message(self, *a):
            pass

    mover = HTTPServer(("127.0.0.1", 0), Mover)
    for one in (target, mover):
        threading.Thread(target=one.serve_forever, daemon=True).start()
    try:
        base = f"http://127.0.0.1:{mover.server_port}/api/pride"
        server = live.Server(base)
        server.token = "secret-token-value"
        with pytest.raises(live.CheckFailed) as raised:
            server.raw(base + "/catalog")
        assert "302" in str(raised.value) and "GET /api/pride/catalog" in str(raised.value)
        assert "secret-token-value" not in str(raised.value) and "127.0.0.1" not in str(raised.value)
        code, lines = run(live, base)
        assert code == 1 and lines[-1].startswith("FAIL ping") and "302" in lines[-1]
        assert seen == []
    finally:
        mover.shutdown()
        target.shutdown()


def test_aStarterWithExercisesMissingFromTheRealCatalogFailsClearly(live, base, monkeypatch):
    original = stub.filled

    def lacking(who, starter):
        return {**original(who, starter), "missing": ["Barbell Squat"]}

    monkeypatch.setattr(stub, "filled", lacking)
    # The fixture catalog is small, so "the real value" is stood in for by the fixture's own bar.
    monkeypatch.setattr(live, "REAL_CATALOG", 5)
    code, lines = run(live, base, "--min-exercises", "5")
    assert code == 1 and lines[-1].startswith("FAIL starters") and "is missing" in lines[-1], lines
