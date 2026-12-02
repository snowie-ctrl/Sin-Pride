"""
The real-MySQL smoke test, after Gluttony's server/gluttonySmoke.py at c1ed705: run on plutus against a scratch
database before prideDB is loaded (the route tests only ever meet a fake connection):

    cd /database/API && /database/venv/bin/python -m util.prideSmoke --database pride_smoke

Every connection is switched to the scratch database, and pictures go to a temporary folder, so nothing touches
prideDB or /pool. Prints PASS or FAIL per step and stops at the first failure. The scratch database is dropped after
every run (server/README.md), so each run starts from an empty schema.
"""
import argparse
import hashlib
import re
import secrets
import sys
import tempfile
import uuid
from datetime import date, timedelta
from pathlib import Path

import flask

from . import (DBUtils, prideAdminRoutes as admin, prideCatalog as catalog, prideLogRoutes as log,
               prideRoutes as auth, prideSession as session, prideUserRoutes as user)

A, R = "/api/pride-admin", "/api/pride"
ADMIN_TOKEN = "smoke-admin-" + secrets.token_hex(16)
PASSWORD = "smoke-password"


class SmokeFailed(Exception):
    pass


def check(condition, message):
    if not condition:
        raise SmokeFailed(message)


def scratchConnections(database, connect):
    """Wraps connect so every connection switches to `database`. Only a name containing "smoke" is accepted, so
    prideDB and every other real database are refused."""
    if not re.fullmatch(r"[A-Za-z0-9_]+", database or "") or "smoke" not in database.lower():
        raise ValueError("the smoke test only runs on a scratch database whose name contains smoke, never prideDB")

    def switched(name):
        try:
            conn = connect(name)
            cur = conn.cursor()
            cur.execute(f"USE `{database}`")
            cur.close()
        except Exception as e:
            print(f"smoke: could not open the scratch database: {type(e).__name__}: {e}", file=sys.stderr)
            raise
        return conn
    return switched


def sql(query, params=(), one=False):
    """A statement on the scratch database outside the routes (what the owner would type), committed."""
    with session.database() as (conn, cur):
        cur.execute(query, params)
        rows = cur.fetchall() if query.lstrip().upper().startswith("SELECT") else None
        conn.commit()
    return (rows[0] if rows else None) if one else rows


def call(client, method, path, body=None, expect=200, token=None, admin_=False):
    headers = {}
    if token:
        headers["X-Session-Token"] = token
    if admin_:
        headers["X-Admin-Token"] = ADMIN_TOKEN
    answer = client.open(path, method=method, json=body, headers=headers)
    if answer.status_code != expect:
        text = answer.get_data()[:200].decode("utf-8", "replace")
        raise SmokeFailed(f"{method} {path} gave {answer.status_code}: {text}")
    return answer.get_json(silent=True)


EXERCISES = [  # (key, name, measure, region, primary, equipment)
    ("Smoke_Squat", "Smoke Squat", "weight_reps", "lower", ["quadriceps"], ["barbell"]),
    ("Smoke_Press", "Smoke Press", "weight_reps", "upper", ["shoulders"], ["dumbbell"]),
    ("Smoke_Row", "Smoke Row", "weight_reps", "upper", ["middle back"], ["cable"]),
    ("Smoke_Curl", "Smoke Curl", "weight_reps", "upper", ["biceps"], ["dumbbell"]),
    ("Smoke_Lunge", "Smoke Lunge", "weight_reps", "lower", ["glutes"], ["dumbbell"]),
    ("Smoke_Pushup", "Smoke Pushup", "reps", "upper", ["chest"], ["bodyweight"]),
    ("Smoke_Pullup", "Smoke Pullup", "reps", "upper", ["lats"], ["pull-up bar"]),
    ("Smoke_Plank", "Smoke Plank", "time", "full", ["abdominals"], ["bodyweight"]),
    ("Smoke_Run", "Smoke Run", "distance_time", "lower", ["quadriceps"], ["other"]),
    ("Smoke_Calf", "Smoke Calf Raise", "weight_reps", "lower", ["calves"], ["machine"]),
    ("Smoke_Shrug", "Smoke Shrug", "weight_reps", "upper", ["traps"], ["barbell"]),
]


def batch(leaveOut=()):
    """The import batch: eleven exercises, so hiding one stays under the 10% guard."""
    exercises = []
    for key, name, measure, region, primary, equipment in EXERCISES:
        if key in leaveOut:
            continue
        exercises.append({"key": key, "licence": "Unlicense", "name": name, "category": "strength",
                          "level": "beginner", "measure": measure, "region": region, "primary": primary,
                          "secondary": [], "equipment": equipment, "steps": ["Smoke step."], "pictures": [],
                          "hash": hashlib.sha1(key.encode()).hexdigest()})
    return {"source": "smoke", "exercises": exercises}


def workout(day, routineId, exerciseId, itemId, sets, clientId=None):
    return {"clientId": clientId or str(uuid.uuid4()), "performedOn": day.isoformat(), "routineId": routineId,
            "note": None, "exercises": [{"exerciseId": exerciseId, "itemId": itemId, "note": None, "sets": [
                {"warmup": False, "weight": w, "weightUnit": "lb", "reps": r, "seconds": None, "distance": None,
                 "distanceUnit": None} for w, r in sets]}]}


def asText(value):
    """Some mysql.connector versions answer a system variable as bytes."""
    return value.decode() if isinstance(value, (bytes, bytearray)) else value


def steps():
    today = date.today()

    def timezone(client, state):
        with session.database() as (conn, cur):
            cur.execute("SELECT @@session.time_zone AS tz, TIMESTAMPDIFF(SECOND, UTC_TIMESTAMP(), NOW()) AS drift")
            row = cur.fetchone()
        check(asText(row["tz"]) == "+00:00" and row["drift"] == 0, f"the session clock is not UTC: {row}")
        return "time_zone +00:00, NOW() = UTC_TIMESTAMP()"

    def seed(client, state):
        answer = call(client, "POST", f"{A}/import", batch(), admin_=True)
        check(answer["changed"] == 0 and answer["unchanged"] == 0,
              "the scratch database is not empty: drop and recreate it")
        check(answer["added"] == 11 and answer["version"], f"import: {answer}")
        return "11 exercises imported"

    def signup(client, state):
        for who in ("user", "other"):
            key = "smoke-key-" + secrets.token_hex(8)
            sql("INSERT INTO LoginKeys (KeyValue) VALUES (%s)", (key,))
            made = call(client, "POST", f"{R}/auth", {"username": f"smoke-{who}", "password": PASSWORD,
                                                       "fingerprint": "smoke-device-" + secrets.token_hex(8), "key": key})
            check(made["status"] == "ok" and len(made["token"]) == 64, f"sign-up: {made.get('status')}")
            state[who] = {"uid": made["UID"], "token": made["token"]}
        return "two accounts signed up with keys"

    def tokens(client, state):
        rows = sql("SELECT Token FROM Sessions WHERE UserID = %s", (state["user"]["uid"],))
        check([r["Token"] for r in rows] == [session.tokenKey(state["user"]["token"])],
              "the session row does not hold the token's hash")
        return "Sessions keeps the SHA-256"

    def catalogStep(client, state):
        t = state["user"]["token"]
        data = call(client, "GET", f"{R}/catalog", token=t)["data"]
        check(len(data["exercises"]) == 11 and data["version"], f"catalog: {len(data['exercises'])}")
        state["ids"] = {e["key"]: e["id"] for e in data["exercises"]}
        again = call(client, "GET", f"{R}/catalog?version={data['version']}", token=t)["data"]
        check(again.get("unchanged") is True, f"same version: {again}")
        return "11 listed, unchanged on the same version"

    def program(client, state):
        t, ids = state["user"]["token"], state["ids"]
        made = call(client, "POST", f"{R}/programs", {"title": "Smoke Program"}, token=t)["data"]
        check(made["active"], "the first program is not active")
        pid = made["id"]
        for title in ("A", "B"):
            made = call(client, "POST", f"{R}/routines", {"programId": pid, "title": title}, token=t)["data"]
        a, b = (r["id"] for r in made["routines"])
        made = call(client, "POST", f"{R}/routine-items", {"routineId": a, "exerciseId": ids["Smoke_Squat"],
                    "sets": 2, "repsMin": 5, "repsMax": 5, "targetWeight": 100, "targetUnit": "lb"}, token=t)["data"]
        made = call(client, "POST", f"{R}/routine-items", {"routineId": b, "exerciseId": ids["Smoke_Press"]},
                    token=t)["data"]
        call(client, "PUT", f"{R}/programs/{pid}/days", {"days": [0, 2, 4]}, token=t)
        flipped = call(client, "POST", f"{R}/routines/reorder", {"programId": pid, "order": [b, a]}, token=t)["data"]
        check([r["id"] for r in flipped["routines"]] == [b, a], "the reorder did not stick")
        made = call(client, "POST", f"{R}/routines/reorder", {"programId": pid, "order": [a, b]}, token=t)["data"]
        check([d["weekday"] for d in made["days"]] == [0, 2, 4] and made["schedule"] == "rotation",
              f"days: {made['days']}")
        squat = made["routines"][0]["items"][0]
        state.update(program=pid, a=a, b=b, squatItem=squat["id"])
        return "program, two routines, two items, days, reorder"

    def todayStep(client, state):
        data = call(client, "GET", f"{R}/today?date={today.isoformat()}", token=state["user"]["token"])["data"]
        check(data["nextUp"]["routineId"] == state["a"], f"next up: {data['nextUp']}")
        check([i["id"] for i in data["nextUp"]["items"]] == [state["squatItem"]], "next up's items")
        return "next up A with its squat"

    def logStep(client, state):
        t, ids = state["user"]["token"], state["ids"]
        body = workout(today - timedelta(days=3), state["a"], ids["Smoke_Squat"], state["squatItem"],
                       [(100, 5), (100, 5)])
        saved = call(client, "POST", f"{R}/workouts", body, token=t)["data"]
        check(saved["crowns"] == [], f"a first workout earned crowns: {saved['crowns']}")
        check([s["weight"] for s in saved["suggestions"]] == [110], f"step-up: {saved['suggestions']}")
        again = call(client, "POST", f"{R}/workouts", body, token=t)["data"]
        check(again["workout"]["id"] == saved["workout"]["id"], "a resent clientId was stored twice")
        state["w1"] = saved["workout"]["id"]
        return "no crowns, a step-up to 110 lb, a resend stored once"

    def crown(client, state):
        t, ids = state["user"]["token"], state["ids"]
        saved = call(client, "POST", f"{R}/workouts", workout(today - timedelta(days=2), state["a"],
                     ids["Smoke_Squat"], state["squatItem"], [(105, 5), (105, 5)]), token=t)["data"]
        check("heaviest" in [c["kind"] for c in saved["crowns"]], f"crowns: {saved['crowns']}")
        state["w2"] = saved["workout"]["id"]
        return "a heavier squat is a New crown"

    def listStep(client, state):
        rows = call(client, "GET", f"{R}/workouts", token=state["user"]["token"])["data"]
        check([r["id"] for r in rows] == [state["w2"], state["w1"]], f"order: {[r['id'] for r in rows]}")
        check(all(r["exerciseCount"] == 1 and r["setCount"] == 2 for r in rows), f"counts: {rows}")
        return "two rows, newest first, counted"

    def edit(client, state):
        t, ids = state["user"]["token"], state["ids"]
        call(client, "PUT", f"{R}/workouts/{state['w1']}", workout(today - timedelta(days=3), state["a"],
             ids["Smoke_Squat"], state["squatItem"], [(100, 5), (100, 5), (100, 4)]), token=t)
        shown = call(client, "GET", f"{R}/workouts/{state['w1']}", token=t)["data"]
        check(len(shown["exercises"][0]["sets"]) == 3, "the edit's sets")
        stored = sql("SELECT COUNT(*) AS n FROM WorkoutSets s JOIN WorkoutExercises we "
                     "ON we.WorkoutExerciseID = s.WorkoutExerciseID WHERE we.WorkoutID = %s", (state["w1"],), one=True)
        check(stored["n"] == 3, f"WorkoutSets after the edit: {stored['n']}")
        return "3 sets shown and stored"

    def recordsStep(client, state):
        t, squat = state["user"]["token"], state["ids"]["Smoke_Squat"]
        found = {r["exerciseId"]: r for r in call(client, "GET", f"{R}/records", token=t)["data"]}
        heaviest = [r for r in found.get(squat, {}).get("records", []) if r["kind"] == "heaviest"]
        check(heaviest and heaviest[0]["weight"] == 105, f"records: {found.get(squat)}")
        points = call(client, "GET", f"{R}/progress/{squat}", token=t)["data"]["points"]
        check(len(points) == 2, f"points: {len(points)}")
        return "heaviest 105 lb, two points"

    def accept(client, state):
        # Both workouts followed A, so /today now says B is next up; A's open step-up is read from A's draft.
        t = state["user"]["token"]
        draft = call(client, "GET", f"{R}/workouts/draft?routineId={state['a']}", token=t)["data"]
        open_ = [i["suggestion"] for i in draft["items"] if i["id"] == state["squatItem"] and i["suggestion"]]
        check(open_ and open_[0]["kind"] == "increase", f"no open step-up on the squat: {draft['items']}")
        call(client, "POST", f"{R}/suggestions/{open_[0]['id']}/accept", token=t)
        prog = call(client, "GET", f"{R}/programs/{state['program']}", token=t)["data"]
        target = prog["routines"][0]["items"][0]["targetWeight"]
        check(target == open_[0]["weight"], f"target {target}, proposed {open_[0]['weight']}")
        state["target"] = target
        return f"taken: the squat now targets {target} lb"

    def delete(client, state):
        # Withdrawing the step-up rests on the crown step's 105 lb staying under the accepted 110 lb target.
        t, ids = state["user"]["token"], state["ids"]
        saved = call(client, "POST", f"{R}/workouts", workout(today - timedelta(days=1), state["a"],
                     ids["Smoke_Squat"], state["squatItem"], [(state["target"], 5)] * 2), token=t)["data"]
        check(saved["suggestions"], "the third workout made no step-up")
        sid, w3 = saved["suggestions"][0]["id"], saved["workout"]["id"]
        call(client, "DELETE", f"{R}/workouts/{w3}", token=t)
        row = sql("SELECT State, BasedOnWorkoutID FROM Suggestions WHERE SuggestionID = %s", (sid,), one=True)
        check(row["State"] == "withdrawn" and row["BasedOnWorkoutID"] is None, f"after the delete: {row}")
        return "the deleted workout's step-up withdrawn, its link NULL"

    def hidden(client, state):
        t = state["user"]["token"]
        answer = call(client, "POST", f"{A}/import", batch(leaveOut={"Smoke_Press"}), admin_=True)
        check(answer["hidden"] == 1, f"import: {answer}")
        listed = {e["key"]: e for e in call(client, "GET", f"{R}/catalog", token=t)["data"]["exercises"]}
        check(listed["Smoke_Press"]["removed"] is True, "the press is not marked removed")
        draft = call(client, "GET", f"{R}/workouts/draft?routineId={state['b']}", token=t)["data"]
        check(draft["items"] == [] and draft["leftOut"] == 1, f"draft: {draft}")
        return "hidden, marked removed, left out of B's draft"

    def own(client, state):
        t = state["user"]["token"]
        made = call(client, "POST", f"{R}/exercises", {"name": "Smoke Sandbag", "measure": "weight_reps",
                    "primary": ["forearms"], "equipment": ["other"]}, token=t)["data"]
        call(client, "POST", f"{R}/workouts", workout(today, None, made["id"], None, [(50, 10)]), token=t)
        gone = call(client, "DELETE", f"{R}/exercises/{made['id']}", token=t)["data"]
        check(gone["hidden"] is True, f"delete: {gone}")
        return "logged, then hidden on delete"

    def ramp(client, state):
        t, ids = state["user"]["token"], state["ids"]
        made = call(client, "POST", f"{R}/routine-items", {
            "routineId": state["a"], "exerciseId": ids["Smoke_Curl"], "targetUnit": "lb",
            "ramp": [{"repsMin": 10, "repsMax": 12, "targetWeight": 20}, {"repsMin": 8, "repsMax": 10, "targetWeight": 30},
                     {"repsMin": 6, "repsMax": 8, "targetWeight": 40}]}, token=t)["data"]
        curl = next(i for i in made["routines"][0]["items"] if i["exerciseId"] == ids["Smoke_Curl"])
        check(curl["sets"] == 3 and [s["targetWeight"] for s in curl["ramp"]] == [20, 30, 40], f"ramp: {curl}")
        stored = sql("SELECT SetNo, RepsMin, RepsMax, TargetWeight FROM RoutineItemSets WHERE ItemID = %s "
                     "ORDER BY SetNo", (curl["id"],))
        check([(r["SetNo"], r["RepsMax"], float(r["TargetWeight"])) for r in stored] == [(1, 12, 20.0), (2, 10, 30.0),
              (3, 8, 40.0)], f"RoutineItemSets: {stored}")
        row = sql("SELECT RepsMin, RepsMax, TargetWeight, TargetUnit FROM RoutineItems WHERE ItemID = %s",
                  (curl["id"],), one=True)
        check(row["RepsMin"] is None and row["TargetWeight"] is None and row["TargetUnit"] == "lb",
              f"the item's own row: {row}")
        state["curlItem"] = curl["id"]
        return "a curl ramp 20/30/40 lb: three set rows, the item's own reps and weight NULL"

    def rampStep(client, state):
        t, ids = state["user"]["token"], state["ids"]
        saved = call(client, "POST", f"{R}/workouts", workout(today, state["a"], ids["Smoke_Curl"], state["curlItem"],
                     [(20, 12), (30, 10), (40, 8)]), token=t)["data"]
        shifts = [s for s in saved["suggestions"] if s["itemId"] == state["curlItem"]]
        check(shifts and shifts[0]["shift"] == 5 and shifts[0]["unit"] == "lb" and shifts[0]["weight"] is None,
              f"step-up: {saved['suggestions']}")
        row = sql("SELECT ProposedShift, ProposedWeight FROM Suggestions WHERE SuggestionID = %s", (shifts[0]["id"],),
                  one=True)
        check(float(row["ProposedShift"]) == 5.0 and row["ProposedWeight"] is None, f"the suggestion row: {row}")
        call(client, "POST", f"{R}/suggestions/{shifts[0]['id']}/accept", token=t)
        prog = call(client, "GET", f"{R}/programs/{state['program']}", token=t)["data"]
        curl = next(i for i in prog["routines"][0]["items"] if i["id"] == state["curlItem"])
        check([s["targetWeight"] for s in curl["ramp"]] == [25, 35, 45], f"after taking it: {curl['ramp']}")
        return "every set topped out: a +5 lb shift, taken: 25/35/45 lb"

    def setDays(client, state):
        t, a, b, pid = state["user"]["token"], state["a"], state["b"], state["program"]
        made = call(client, "PUT", f"{R}/programs/{pid}/schedule", {"schedule": "days"}, token=t)["data"]
        want = [{"weekday": 0, "routineId": a}, {"weekday": 2, "routineId": b}, {"weekday": 4, "routineId": a}]
        check(made["schedule"] == "days" and made["days"] == want, f"seeded: {made['schedule']} {made['days']}")
        refused = call(client, "PUT", f"{R}/programs/{pid}/days", {"days": [1]}, token=t, expect=400)
        check(refused["field"] == "schedule", f"/days on set days: {refused}")
        row = sql("SELECT Schedule FROM Programs WHERE ProgramID = %s", (pid,), one=True)
        check(row["Schedule"] == "days", f"Programs.Schedule: {row}")
        return "switched to set days, filled Mon A, Wed B, Fri A; /days refused"

    def todayDays(client, state):
        t, a, b = state["user"]["token"], state["a"], state["b"]
        monday = today + timedelta(days=7 - today.weekday())          # next week's: no workout on it or after
        tuesday = monday + timedelta(days=1)
        mon = call(client, "GET", f"{R}/today?date={monday.isoformat()}", token=t)["data"]
        check(mon["schedule"] == "days" and mon["restDay"] is False and mon["today"]["routineId"] == a
              and mon["nextUp"]["routineId"] == a and mon["plannedDay"] == monday.isoformat(), f"Monday: {mon}")
        tue = call(client, "GET", f"{R}/today?date={tuesday.isoformat()}", token=t)["data"]
        check(tue["restDay"] is True and tue["today"] is None and tue["nextUp"]["routineId"] == b
              and tue["plannedDay"] == (monday + timedelta(days=2)).isoformat(), f"Tuesday: {tue}")
        byDate = {d["date"]: d for d in tue["week"]}
        check(byDate[monday.isoformat()]["routine"]["routineId"] == a and byDate[tuesday.isoformat()]["routine"] is None,
              f"the week: {tue['week']}")
        draft = call(client, "GET", f"{R}/workouts/draft?date={tuesday.isoformat()}", token=t)["data"]
        check(draft["routineId"] == b, f"the draft for Tuesday: {draft['routineId']}")
        return "Monday is A's day; Tuesday a rest day with B next; the draft follows the date"

    def dayGone(client, state):
        t, a, pid = state["user"]["token"], state["a"], state["program"]
        made = call(client, "DELETE", f"{R}/routines/{state['b']}", token=t)["data"]
        check(made["days"] == [{"weekday": 0, "routineId": a}, {"weekday": 4, "routineId": a}], f"days: {made['days']}")
        row = sql("SELECT RoutineID FROM ProgramDays WHERE ProgramID = %s AND Weekday = 2", (pid,), one=True)
        check(row is not None and row["RoutineID"] is None, f"Wednesday's row: {row}")
        return "B deleted: Wednesday's row kept with its routine NULL, a rest day"

    def stranger(client, state):
        t = state["other"]["token"]
        check(call(client, "GET", f"{R}/workouts", token=t)["data"] == [], "a stranger sees workouts")
        call(client, "GET", f"{R}/workouts/{state['w2']}", token=t, expect=404)
        return "sees nothing of smoke-user's"

    def signout(client, state):
        t = state["user"]["token"]
        call(client, "POST", f"{R}/signout", token=t)
        call(client, "GET", f"{R}/today?date={today.isoformat()}", token=t, expect=401)
        return "signed out; the token is refused"

    return [("timezone", timezone), ("seed", seed), ("signup", signup), ("tokens", tokens),
            ("catalog", catalogStep), ("program", program), ("today", todayStep), ("log", logStep),
            ("crown", crown), ("list", listStep), ("edit", edit), ("records", recordsStep), ("accept", accept),
            ("delete", delete), ("hidden", hidden), ("own", own), ("ramp", ramp), ("rampStep", rampStep),
            ("setDays", setDays), ("todayDays", todayDays), ("dayGone", dayGone), ("stranger", stranger),
            ("signout", signout)]


STEP_NAMES = ["timezone", "seed", "signup", "tokens", "catalog", "program", "today", "log", "crown", "list", "edit",
              "records", "accept", "delete", "hidden", "own", "ramp", "rampStep", "setDays", "todayDays", "dayGone",
              "stranger", "signout"]


def runSteps(client, out=print):
    state = {}
    for name, step in steps():
        try:
            detail = step(client, state)
        except SmokeFailed as e:
            out(f"FAIL {name}: {e}")
            return False
        except Exception as e:
            out(f"FAIL {name}: {type(e).__name__}: {e}")
            return False
        out(f"PASS {name}: {detail}")
    return True


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__.strip().splitlines()[0])
    parser.add_argument("--database", required=True, help="the scratch database (its name must contain smoke)")
    args = parser.parse_args(argv)
    DBUtils.initConnection = scratchConnections(args.database, DBUtils.initConnection)
    admin.adminToken = lambda: ADMIN_TOKEN
    with tempfile.TemporaryDirectory(prefix="pride-smoke-") as media:
        catalog.MEDIA_ROOT = Path(media)
        app = flask.Flask("pride-smoke")
        app.register_blueprint(admin.prideAdminBP, url_prefix=A)
        app.register_blueprint(auth.prideBP, url_prefix=R)
        app.register_blueprint(user.prideUserBP, url_prefix=R)
        app.register_blueprint(log.prideLogBP, url_prefix=R)
        return 0 if runSteps(app.test_client()) else 1


if __name__ == "__main__":
    sys.exit(main())
