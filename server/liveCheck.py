"""
The rollout's live check (milestone 4), written after Gluttony's server/liveCheck.py at c1ed705: every route the app
calls, against the real server, from this PC, with a throwaway account named claude-check that the owner deletes
afterwards. Never deployed. Run it on the LAN base first (signing up), then through the tunnel (signing in, with
--outside):

    server\\.venv\\Scripts\\python.exe server\\liveCheck.py --base <base> --username claude-check --sign-up
    server\\.venv\\Scripts\\python.exe server\\liveCheck.py --base <public base> --username claude-check --outside

A base ends in /api/pride. The password comes from PRIDE_CHECK_PASSWORD and, with --sign-up, the login key from
PRIDE_CHECK_KEY; neither is ever printed, nor is the session token. After a run that signed up, rerun without
--sign-up (signing up again answers 409 username_taken). The sweep and the cleanup delete every workout and program
the account holds, so the username must start with claude-check (--any-username lifts that, for the stub tests
only). A redirect is never followed: it is a FAIL. Prints PASS or FAIL per step and stops at the first failure.
Whatever happens, every workout and program the account holds is deleted before it signs out, so the
account only ever holds the check's own data. Standard library only.
"""
import argparse
import json
import os
import sys
import urllib.error
import urllib.request
import uuid
from datetime import datetime

AGENT = "PrideLiveCheck/1.0"
SUFFIX = "/api/pride"
REAL_CATALOG = 800


class CheckFailed(Exception):
    pass


def check(condition, message):
    if not condition:
        raise CheckFailed(message)


def plain(text):
    """Text for the console: ASCII only, whatever the server sent."""
    return str(text).encode("ascii", "backslashreplace").decode("ascii")


def attempt(call, *arguments):
    """One cleanup call. A cleanup that fails is not worth hiding the step's own FAIL line for, so it is swallowed."""
    try:
        return call(*arguments)
    except Exception:
        return None


class NoRedirect(urllib.request.HTTPRedirectHandler):
    """A 3xx is never followed: following would send X-Session-Token to wherever Location names, and a redirect to
    a 404 page could pass the outside step. With no new request, urllib surfaces the 3xx as an HTTPError."""

    def redirect_request(self, *args, **kwargs):
        return None


OPENER = urllib.request.build_opener(NoRedirect)


class Server:
    """One device talking to one base URL, as the app does: the token once signed in. The fingerprint goes only to
    /auth, in its body."""

    def __init__(self, base):
        self.base = base.rstrip("/")
        self.root = self.base[: -len(SUFFIX)]
        self.token = None

    def raw(self, url, method="GET", body=None, signed=True):
        data = json.dumps(body, ensure_ascii=False).encode("utf-8") if body is not None else None
        request = urllib.request.Request(url, data=data, method=method)
        request.add_header("User-Agent", AGENT)
        if data is not None:
            request.add_header("Content-Type", "application/json")
        if signed and self.token:
            request.add_header("X-Session-Token", self.token)
        try:
            with OPENER.open(request, timeout=30) as answer:
                return answer.status, answer.headers.get("Content-Type", ""), answer.read()
        except urllib.error.HTTPError as error:
            if 300 <= error.code < 400:
                raise CheckFailed(f"{method} {url[len(self.root):] or '/'} gave {error.code}, a redirect: "
                                  f"a redirect is never followed")
            return error.code, error.headers.get("Content-Type", ""), error.read()
        except (urllib.error.URLError, OSError) as error:
            raise CheckFailed(f"{method} {url[len(self.root):] or '/'} reached nothing: "
                              f"{getattr(error, 'reason', error)}")

    def call(self, method, path, body=None, expect=200, signed=True):
        status, kind, data = self.raw(self.base + path, method, body, signed)
        if status != expect:
            raise CheckFailed(f"{method} {path} gave {status}: {data[:200].decode('utf-8', 'replace')}")
        return json.loads(data) if "json" in kind else data

    def get(self, path, **kw):
        return self.call("GET", path, **kw)

    def post(self, path, body=None, **kw):
        return self.call("POST", path, body if body is not None else {}, **kw)

    def put(self, path, body=None, **kw):
        return self.call("PUT", path, body if body is not None else {}, **kw)

    def delete(self, path, **kw):
        return self.call("DELETE", path, **kw)


def removeAll(s):
    """Deletes every workout, then every program, this account holds; returns how many went. Each call through
    attempt, so one that fails does not stop the rest."""
    gone = 0
    for row in attempt(lambda: s.get("/workouts")["data"]) or []:
        gone += attempt(lambda: s.delete(f"/workouts/{row['id']}") and 1) or 0
    for row in attempt(lambda: s.get("/programs")["data"]) or []:
        gone += attempt(lambda: s.delete(f"/programs/{row['id']}") and 1) or 0
    return gone


def setsOf(item):
    """The sets to log for a draft item: its targets, 20 lb when it names no weight."""
    unit = item.get("targetUnit") or "lb"
    out = []
    for _ in range(max(1, min(item.get("sets") or 1, 20))):
        one = {"warmup": False, "weight": None, "weightUnit": None, "reps": None, "seconds": None,
               "distance": None, "distanceUnit": None}
        measure = item.get("measure")
        if measure == "weight_reps":
            one.update(weight=item.get("targetWeight") or 20, weightUnit=unit, reps=item.get("repsMin") or 8)
        elif measure == "reps":
            one.update(reps=item.get("repsMin") or 8)
        elif measure == "time":
            one.update(seconds=item.get("targetSeconds") or 30)
        else:
            one.update(distance=item.get("targetDistance") or 1, distanceUnit=item.get("distanceUnit") or "km",
                       seconds=item.get("targetSeconds") or 600)
        out.append(one)
    return out


def steps(args, password, key):
    def ping(s, state):
        check(s.get("/ping", signed=False).get("status") == "ok", "ping did not answer ok")
        return "answers"

    def signIn(s, state):
        body = {"username": args.username, "password": password, "fingerprint": "claude-check-" + uuid.uuid4().hex}
        if args.sign_up:
            body["key"] = key
        made = s.post("/auth", body, signed=False)
        check(made.get("status") == "ok" and made.get("token"), f"signing in answered {made.get('status')}")
        s.token = made["token"]
        return "signed up with the key" if args.sign_up else "signed in"

    def catalog(s, state):
        data = s.get("/catalog")["data"]
        exercises = data.get("exercises") or []
        check(data.get("version"), "the catalog has no version")
        check(len(exercises) >= args.min_exercises, f"the catalog has {len(exercises)} exercises, "
              f"fewer than {args.min_exercises}")
        check(all(e.get("name") and e.get("measure") for e in exercises), "an exercise has no name or measure")
        pick = next((e for e in exercises if e["measure"] == "weight_reps" and e.get("pictures")
                     and not e.get("removed")), None)
        check(pick, "no weight_reps exercise has pictures")
        picture = s.get(f"/pictures/{pick['pictures'][0]}")
        check(isinstance(picture, bytes) and picture[:2] == b"\xff\xd8", f"picture {pick['pictures'][0]} is not a JPEG")
        state["exercise"] = pick["id"]
        return f"{len(exercises)} exercises; {pick['name']}'s picture is a JPEG"

    def profile(s, state):
        found = s.get("/profile")["data"]
        want = {"units", "goal", "daysPerWeek", "upperIncrement", "lowerIncrement", "weekStart", "introState",
                "equipment"}
        check(want <= set(found), f"the profile lacks {sorted(want - set(found))}")
        check(s.put("/profile", {"units": "lb"})["data"].get("units") == "lb", "units did not become lb")
        return "has its keys; units set to lb"

    def sweep(s, state):
        return f"removed {removeAll(s)}"

    def starters(s, state):
        listed = s.get("/starters")["data"]
        check(len(listed) == 3, f"{len(listed)} starters, not 3")
        suggested = [x for x in listed if x.get("suggested")]
        check(len(suggested) == 1, f"{len(suggested)} starters are suggested, not 1")
        pick = suggested[0]
        usable = bool(pick["routines"]) and bool(pick["routines"][0].get("items"))
        if usable and args.min_exercises >= REAL_CATALOG:
            check(not pick.get("missing"), f"{pick['key']} is missing {pick['missing']} from the real catalog")
        if usable:
            program = s.post(f"/starters/{pick['key']}/adopt")["data"]
            how = f"adopted {pick['key']}"
        else:
            # The suggested starter's first routine has no exercises here: only a small catalog (the stub's
            # fixture) does that. On the real import it is a defect, so it is only tolerated when --min-exercises
            # was lowered.
            check(args.min_exercises < REAL_CATALOG,
                  f"{pick['key']}'s first routine has no exercises in the real catalog")
            program = s.post("/programs", {"title": "claude-check program"})["data"]
            program = s.post("/routines", {"programId": program["id"], "title": "Day one"})["data"]
            program = s.post("/routine-items", {"routineId": program["routines"][0]["id"],
                                                "exerciseId": state["exercise"]})["data"]
            how = f"did not adopt a starter ({pick['key']} has none of its exercises here); made a small program itself"
        check(program.get("active"), "the program is not active")
        check(program["routines"] and program["routines"][0]["items"], "the program has no items")
        state["program"] = program
        return how

    def today(s, state):
        data = s.get(f"/today?date={datetime.now().date().isoformat()}")["data"]
        first = state["program"]["routines"][0]["id"]
        found = (data.get("nextUp") or {}).get("routineId")
        check(found == first, f"next up is {found}, not the program's first routine {first}")
        state["routine"] = first
        return "next up is the program's first routine"

    def draft(s, state):
        data = s.get(f"/workouts/draft?routineId={state['routine']}")["data"]
        check(data["items"], "the draft has no items")
        check(all(i.get("exerciseId") and i.get("sets") for i in data["items"]), "a draft item has no targets")
        check("leftOut" in data, "the draft has no leftOut")
        state["draft"] = data["items"]
        return f"{len(data['items'])} items with targets; leftOut {data['leftOut']}"

    def log(s, state):
        body = {"clientId": str(uuid.uuid4()), "performedOn": datetime.now().date().isoformat(),
                "routineId": state["routine"], "note": None,
                "exercises": [{"exerciseId": i["exerciseId"], "itemId": i["id"], "note": None, "sets": setsOf(i)}
                              for i in state["draft"]]}
        made = s.post("/workouts", body)["data"]
        check(made.get("workout", {}).get("id"), "no workout came back")
        again = s.post("/workouts", body)["data"]
        check(again["workout"]["id"] == made["workout"]["id"], "the same clientId made a second workout")
        state["workout"] = made["workout"]
        return f"workout stored once for its clientId, {len(body['exercises'])} exercises"

    def history(s, state):
        w = state["workout"]
        check(any(r["id"] == w["id"] for r in s.get("/workouts")["data"]), "the workout is not in the history")
        listed = {r["exerciseId"] for r in s.get("/records")["data"]}
        check({e["exerciseId"] for e in w["exercises"]} <= listed, "the records lack a logged exercise")
        first = w["exercises"][0]["exerciseId"]
        check(s.get(f"/progress/{first}")["data"]["points"], f"exercise {first} has no progress point")
        return "in the history, the records and the progress"

    def edit(s, state):
        shown = s.get(f"/workouts/{state['workout']['id']}")["data"]
        exercises = [{"exerciseId": e["exerciseId"], "itemId": e["itemId"], "note": e["note"],
                      "sets": list(e["sets"])} for e in shown["exercises"]]
        before = len(exercises[0]["sets"])
        exercises[0]["sets"].append(dict(exercises[0]["sets"][-1]))
        s.put(f"/workouts/{shown['id']}", {"performedOn": shown["performedOn"], "routineId": shown["routineId"],
                                           "note": shown["note"], "exercises": exercises})
        after = s.get(f"/workouts/{shown['id']}")["data"]["exercises"][0]["sets"]
        check(len(after) == before + 1, f"{len(after)} sets after the edit, not {before + 1}")
        return "one set more, and read back"

    def devices(s, state):
        current = [d for d in s.get("/devices")["data"] if d.get("current")]
        check(len(current) == 1, f"{len(current)} devices are current, not 1")
        return "exactly one is current"

    def cleanup(s, state):
        removed = removeAll(s)
        state["cleaned"] = True
        check(not s.get("/workouts")["data"] and not s.get("/programs")["data"], "the account still holds data")
        return f"removed {removed}"

    def outside(s, state):
        for path in ("/api/pride-admin/state", "/"):
            status, _, _ = s.raw(s.root + path, signed=False)
            check(status == 404, f"{path} through this host gave {status}, not 404")
        s.get("/catalog", expect=401, signed=False)
        return "no admin route, no root, and the catalog needs a token"

    def signout(s, state):
        s.post("/signout")
        state["signedOut"] = True
        s.get(f"/today?date={datetime.now().date().isoformat()}", expect=401)
        return "the session ends"

    chosen = [("ping", ping), ("sign-in", signIn), ("catalog", catalog), ("profile", profile), ("sweep", sweep),
              ("starters", starters), ("today", today), ("draft", draft), ("log", log), ("history", history),
              ("edit", edit), ("devices", devices), ("cleanup", cleanup)]
    if args.outside:
        chosen.append(("outside", outside))
    return chosen + [("signout", signout)]


def main(argv=None, out=print, env=os.environ):
    parser = argparse.ArgumentParser(description="Pride's routes against the real server, from this PC")
    parser.add_argument("--base", required=True, help="the API base, ending in /api/pride")
    parser.add_argument("--username", required=True)
    parser.add_argument("--sign-up", action="store_true", help="sign up with PRIDE_CHECK_KEY instead of signing in")
    parser.add_argument("--outside", action="store_true", help="also check that nothing else answers on this host")
    parser.add_argument("--any-username", action="store_true",
                        help="allow a username not starting with claude-check (the stub tests only)")
    parser.add_argument("--min-exercises", type=int, default=REAL_CATALOG, help="the fewest exercises the catalog has")
    try:
        args = parser.parse_args(argv)
    except SystemExit:
        return 2
    if not args.base.rstrip("/").endswith(SUFFIX):
        out(f"--base must end in {SUFFIX}, for example http://127.0.0.1/api/pride")
        return 2
    if not args.any_username and not args.username.startswith("claude-check"):
        out("--username must start with claude-check: the check deletes every workout and program the account holds")
        return 2
    password = env.get("PRIDE_CHECK_PASSWORD", "")
    key = env.get("PRIDE_CHECK_KEY", "")
    if len(password) < 8 or (args.sign_up and not key):
        out("set PRIDE_CHECK_PASSWORD (8 or more characters) and, with --sign-up, PRIDE_CHECK_KEY")
        return 2
    server = Server(args.base)
    state = {}
    try:
        for name, step in steps(args, password, key):
            try:
                out(plain(f"PASS {name}: {step(server, state)}"))
            except CheckFailed as failure:
                out(plain(f"FAIL {name}: {failure}"))
                return 1
            except Exception as failure:
                out(plain(f"FAIL {name}: {type(failure).__name__}: {str(failure)[:200]}"))
                return 1
        return 0
    finally:
        if server.token and not state.get("signedOut"):
            if not state.get("cleaned"):
                removeAll(server)
            attempt(server.post, "/signout")


if __name__ == "__main__":
    if hasattr(sys.stdout, "reconfigure"):
        try:
            sys.stdout.reconfigure(errors="backslashreplace")
        except (OSError, ValueError):
            pass
    raise SystemExit(main(sys.argv[1:]))
