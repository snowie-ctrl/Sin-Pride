"""prideRules' planning rules against spec §5 and plan decision 22: tables, one row per case."""
import random
import time
from datetime import date, timedelta

import pytest

from conftest import loadModule

rules = loadModule("prideRules")
SUN = date(2026, 11, 15)          # a Sunday
MON, TUE, WED, SAT = (SUN + timedelta(days=n) for n in (1, 2, 3, 6))


@pytest.mark.parametrize("routines,latest,want", [
    ([], None, None),                 # a program with no routines has nothing next
    ([10, 11, 12], None, 10),         # no workouts yet: the first
    ([10, 11, 12], 10, 11),
    ([10, 11, 12], 12, 10),           # wraps round
    ([10, 11, 12], 99, 10),           # that routine is gone: the first
    ([10, 11, 12], 11, 12),           # logging a different routine moves on from the one logged
    ([10], 10, 10),
])
def test_nextUp(routines, latest, want):
    assert rules.nextUp(routines, latest) == want


@pytest.mark.parametrize("today,days,logged,want", [
    (MON, set(), False, None),        # no planned days: "whenever you're ready"
    (MON, {0, 2, 4}, False, MON),     # today counts
    (MON, {0, 2, 4}, True, WED),      # unless a workout is already logged today
    (TUE, {0, 2, 4}, False, WED),
    (SAT, {0, 2, 4}, False, SAT + timedelta(days=2)),   # wraps past Sunday
    (MON, {0}, True, MON + timedelta(days=7)),          # only today planned and already logged: next week
    (SUN, {6}, False, SUN),
])
def test_plannedDay(today, days, logged, want):
    assert rules.plannedDay(today, days, logged) == want


@pytest.mark.parametrize("today,start,want", [
    (WED, "mon", MON), (MON, "mon", MON), (SUN, "mon", SUN - timedelta(days=6)),
    (SUN, "sun", SUN), (SAT, "sun", SUN), (WED, "sun", SUN),
])
def test_weekStartDate(today, start, want):
    assert rules.weekStartDate(today, start) == want


def test_week():
    days = rules.week(WED, "mon", {0, 2, 4}, {MON})
    assert [d["date"] for d in days] == [(MON + timedelta(days=n)).isoformat() for n in range(7)]
    assert [d["weekday"] for d in days] == list(range(7))
    assert [d["done"] for d in days] == [True, False, False, False, False, False, False]
    # Planned only today and later, never a past day with no workout, never a done day.
    assert [d["planned"] for d in days] == [False, False, True, False, True, False, False]


def test_aDoneDayIsNotAlsoPlanned():
    days = rules.week(MON, "mon", {0}, {MON})
    assert days[0]["done"] is True and days[0]["planned"] is False


def test_aSundayWeekStartingOnSunday():
    days = rules.week(SUN, "sun", {6, 0}, set())
    assert days[0]["date"] == SUN.isoformat() and days[0]["weekday"] == 6
    assert [d["weekday"] for d in days] == [6, 0, 1, 2, 3, 4, 5]
    assert days[0]["planned"] is True and days[1]["planned"] is True


def test_aMissedDayIsNeverShownAsPlanned():
    # Monday and Tuesday are planned weekdays that passed with no workout: they show nothing, today still plans.
    days = rules.week(WED, "mon", {0, 1, 2}, set())
    assert [d["planned"] for d in days[:3]] == [False, False, True]
    assert [d["done"] for d in days[:3]] == [False, False, False]


# ---- Set days (routine planning spec §2): Upper on Mon and Thu, Lower on Tue and Fri ----

UPPER, LOWER = 50, 51
UL = {0: UPPER, 1: LOWER, 3: UPPER, 4: LOWER}
THU, FRI = (SUN + timedelta(days=n) for n in (4, 5))


@pytest.mark.parametrize("today,logged,want", [
    (MON, False, (MON, UPPER)),           # a routine's day: today's own
    (TUE, False, (TUE, LOWER)),           # the calendar decides: Monday's Upper does not carry over
    (MON, True, (TUE, LOWER)),            # already logged today: the next assigned day
    (WED, False, (THU, UPPER)),           # a rest day: the next assigned day
    (FRI, True, (MON + timedelta(days=7), UPPER)),   # wraps into next week
    (SAT, False, (MON + timedelta(days=7), UPPER)),
])
def test_scheduledNextUp(today, logged, want):
    assert rules.scheduledNextUp(today, UL, logged) == want


def test_nothingAssignedHasNothingNext():
    assert rules.scheduledNextUp(MON, {}, False) == (None, None)


@pytest.mark.parametrize("today,logged,want", [
    (WED, False, True), (WED, True, False),   # training anyway on a rest day: not a rest day any more
    (MON, False, False), (SAT, False, True),
])
def test_restDay(today, logged, want):
    assert rules.restDay(today, UL, logged) is want
    assert rules.restDay(today, {}, False) is True


@pytest.mark.parametrize("day,want", [(MON, LOWER), (TUE, UPPER), (WED, UPPER), (FRI, UPPER), (SAT, UPPER)])
def test_nextScheduledAfter(day, want):
    assert rules.nextScheduledAfter(day, UL) == want
    assert rules.nextScheduledAfter(day, {}) is None


def test_trainingEarlyChangesNothingLater():
    # Thursday's Upper logged on Wednesday: Thursday is still Upper.
    assert rules.scheduledNextUp(THU, UL, False) == (THU, UPPER)


@pytest.mark.parametrize("weekdays,routines,stored,want", [
    ([0, 1, 3, 4], [50, 51], {0: None, 1: None, 3: None, 4: None}, UL),     # filled in rotation order
    ([0, 2, 4], [50, 51, 52], {0: None, 2: None, 4: None}, {0: 50, 2: 51, 4: 52}),
    ([], [50, 51], {}, {}),                                                  # no planned days: every day rests
    ([0, 1], [], {0: None, 1: None}, {}),                                    # no routines: nothing to place
    ([0, 1, 3], [50, 51], {0: 51, 1: None, 3: 50}, {0: 51, 3: 50}),          # stored ones come back as they were
    ([0, 1], [50, 51], {0: 99, 1: None}, {0: 50, 1: 51}),                    # only a gone routine stored: fill anew
])
def test_seedAssignments(weekdays, routines, stored, want):
    assert rules.seedAssignments(weekdays, routines, stored) == want


def test_aSetDaysWeekNamesEachDaysRoutine():
    days = rules.week(WED, "mon", set(UL), {MON}, UL)
    assert [d["routineId"] for d in days] == [UPPER, LOWER, None, UPPER, LOWER, None, None]
    # Planned only today and later on an assigned day; a past assigned day with no workout carries only its routine.
    assert [d["planned"] for d in days] == [False, False, False, True, True, False, False]
    assert days[1]["done"] is False and days[1]["planned"] is False and days[1]["routineId"] == LOWER


def test_aRotationWeekHasNoRoutineKey():
    assert all("routineId" not in d for d in rules.week(WED, "mon", {0, 2, 4}, set()))


# ---- Records, crowns, series, last time (spec §5; plan decisions 10-13) ----

D1, D2, D3, D4 = (date(2026, 11, d) for d in (2, 5, 9, 12))


def row(workout, day, setNo=1, exercise=12, item=500, warmup=False, weight=None, unit="lb", reps=None, seconds=None,
        distance=None, dunit=None, order=0, created=0):
    return {"workoutId": workout, "performedOn": day, "createdAt": created, "exerciseId": exercise, "itemId": item,
            "order": order, "setNo": setNo, "warmup": warmup, "weight": weight,
            "weightUnit": unit if weight is not None else None, "reps": reps, "seconds": seconds,
            "distance": distance, "distanceUnit": dunit}


def lifts(workout, day, *pairs, **more):
    """One workout's sets of (weight, reps) pairs."""
    return [row(workout, day, n, weight=w, reps=r, **more) for n, (w, r) in enumerate(pairs, start=1)]


def test_unitsConvert():
    assert rules.toKg(100, "kg") == 100
    assert round(rules.toKg(135, "lb"), 3) == 61.235
    assert round(rules.fromKg(61.235, "lb"), 1) == 135.0
    assert rules.toKg(None, "lb") is None
    assert round(rules.toKm(3, "mi"), 3) == 4.828 and round(rules.toKm(400, "m"), 6) == 0.4 and rules.toKm(None, "km") is None


@pytest.mark.parametrize("weight,reps,want", [
    (100, 10, 133.33), (100, 1, 103.33), (100, 12, 140.0), (100, 13, None), (None, 5, None), (0, 5, None),
    (100, None, None),
])
def test_epley(weight, reps, want):
    got = rules.epley(weight, reps)
    assert (got is None and want is None) or round(got, 2) == want


def test_recordsCompareAcrossUnitsAndShowAsEntered():
    rows = (lifts(1, D1, (60, 5), unit="kg") + lifts(2, D2, (135, 5))
            + [row(2, D2, 2, weight=150, reps=3, warmup=True)])   # a heavier warm-up never counts
    found = {r["kind"]: r for r in rules.records(rows, "weight_reps", "lb")}
    assert set(found) == {"heaviest", "e1rm"}
    # 135 lb is 61.2 kg, above 60 kg: the lb set holds it, shown as entered.
    assert found["heaviest"]["workoutId"] == 2 and found["heaviest"]["weight"] == 135.0
    assert found["heaviest"]["weightUnit"] == "lb" and found["heaviest"]["performedOn"] == "2026-11-05"
    assert found["e1rm"]["estimate"] == 157.5 and found["e1rm"]["estimateUnit"] == "lb"
    assert found["heaviest"]["estimate"] is None


def test_aTieKeepsTheEarlierSet():
    rows = lifts(1, D1, (100, 5)) + lifts(2, D2, (100, 5))
    assert {r["kind"]: r["workoutId"] for r in rules.records(rows, "weight_reps", "lb")} == {"heaviest": 1, "e1rm": 1}


def test_recordsOfEachMeasure():
    reps = [row(1, D1, reps=15), row(1, D1, 2, reps=18), row(2, D2, weight=25, reps=8)]
    found = {r["kind"]: r for r in rules.records(reps, "reps", "lb")}
    assert found["reps"]["reps"] == 18 and found["heaviest"]["weight"] == 25
    timed = [row(1, D1, seconds=60), row(2, D2, seconds=90)]
    assert [(r["kind"], r["seconds"]) for r in rules.records(timed, "time", "lb")] == [("time", 90)]
    ran = [row(1, D1, distance=5, dunit="km", seconds=1500),       # 300 s a km
           row(2, D2, distance=3, dunit="mi", seconds=1440),       # 298 s a km: faster, shorter
           row(3, D3, distance=6, dunit="km")]                     # longest, no time
    found = {r["kind"]: r["workoutId"] for r in rules.records(ran, "distance_time", "kg")}
    assert found == {"distance": 3, "pace": 2}
    assert rules.records([], "weight_reps", "lb") == []


def test_aFirstWorkoutSetsRecordsQuietly():
    assert rules.crownsOf(1, lifts(1, D1, (100, 5)), {12: "weight_reps"}, "lb") == []


def test_aRecordBeatenIsANewCrown():
    rows = lifts(1, D1, (100, 5)) + lifts(2, D2, (105, 5), (100, 8))
    crowns = rules.crownsOf(2, rows, {12: "weight_reps"}, "lb")
    assert [(c["kind"], c["exerciseId"], c["weight"], c["reps"]) for c in crowns] == [
        ("heaviest", 12, 105.0, 5), ("e1rm", 12, 100.0, 8)]


def test_equallingARecordIsNoCrown():
    rows = lifts(1, D1, (100, 5)) + lifts(2, D2, (100, 5))
    assert rules.crownsOf(2, rows, {12: "weight_reps"}, "lb") == []


def test_aCrownLooksOnlyAtWhatCameBefore():
    # Workout 3 was logged the same day as 2 but saved later, so it is after 2; editing 2 compares it with 1 only.
    rows = (lifts(1, D1, (100, 5)) + lifts(2, D2, (110, 5), created=1) + lifts(3, D2, (120, 5), created=2))
    assert [c["kind"] for c in rules.crownsOf(2, rows, {12: "weight_reps"}, "lb")] == ["heaviest", "e1rm"]
    assert [c["weight"] for c in rules.crownsOf(3, rows, {12: "weight_reps"}, "lb")] == [120.0, 120.0]


def test_noValueBeforeIsNothingToBeat():
    # A reps exercise first logged without added weight: the first weighted workout has no heaviest crown.
    rows = [row(1, D1, reps=10), row(2, D2, weight=10, reps=10)]
    assert rules.crownsOf(2, rows, {12: "reps"}, "lb") == []


def test_latestCrownsAreNewestFirst():
    rows = (lifts(1, D1, (100, 5)) + lifts(2, D2, (105, 5)) + lifts(3, D3, (100, 5))
            + lifts(4, D4, (110, 5)) + [row(4, D4, exercise=13, item=None, seconds=30, order=1)])
    crowns = rules.latestCrowns(rows, {12: "weight_reps", 13: "time"}, "lb", limit=3)
    assert [(c["workoutId"], c["kind"]) for c in crowns] == [(4, "heaviest"), (4, "e1rm"), (2, "heaviest")]
    assert crowns[0]["performedOn"] == "2026-11-12"


def test_recordsByExerciseNewestLoggedFirst():
    rows = lifts(1, D1, (100, 5)) + [row(2, D2, exercise=13, item=None, seconds=30)]
    found = rules.recordsByExercise(rows, {12: "weight_reps", 13: "time"}, "lb")
    assert [(e["exerciseId"], e["measure"], e["lastOn"]) for e in found] == [
        (13, "time", "2026-11-05"), (12, "weight_reps", "2026-11-02")]
    assert [r["kind"] for r in found[1]["records"]] == ["heaviest", "e1rm"]


def test_seriesHasAPointAWorkout():
    rows = (lifts(1, D1, (100, 10), (100, 8)) + [row(1, D1, 3, weight=50, reps=10, warmup=True)]
            + lifts(2, D2, (50, 10), unit="kg"))
    points = rules.series(rows, "weight_reps", "lb")
    assert [p["workoutId"] for p in points] == [1, 2]
    first, second = points
    assert first["performedOn"] == "2026-11-02" and first["value"] == 100.0
    assert first["best"]["reps"] == 10 and first["estimate"] == 133.3
    assert first["volume"] == 1800.0                  # working sets only: 100 x 10 + 100 x 8
    assert first["crowns"] == []
    assert second["value"] == 110.2 and second["crowns"] == ["heaviest", "e1rm"]   # 50 kg is 110.2 lb


def test_seriesOfTheOtherMeasures():
    assert [p["value"] for p in rules.series([row(1, D1, reps=12), row(2, D2, reps=15)], "reps", "lb")] == [12, 15]
    assert rules.series([row(1, D1, reps=12)], "reps", "lb")[0]["volume"] is None
    assert [p["value"] for p in rules.series([row(1, D1, seconds=45)], "time", "lb")] == [45]
    ran = rules.series([row(1, D1, distance=5, dunit="km", seconds=1500)], "distance_time", "lb")
    assert ran[0]["value"] == 3.11                    # in miles for a person who uses lb
    assert ran[0]["estimate"] is None and ran[0]["volume"] is None


def test_lastTimePrefersTheSameItem():
    rows = (lifts(1, D1, (100, 8), item=500) + lifts(2, D2, (90, 8), item=None)
            + [row(1, D1, 2, weight=50, reps=10, warmup=True, item=500)])
    last = rules.lastFor(500, 12, rows)
    assert last["workoutId"] == 1 and last["performedOn"] == "2026-11-02"
    assert [(s["weight"], s["warmup"]) for s in last["sets"]] == [(100.0, False), (50.0, True)]
    # An item never logged falls back to the exercise's latest workout.
    assert rules.lastFor(501, 12, rows)["workoutId"] == 2
    assert rules.lastFor(501, 99, rows) is None


def test_lastTimeKeepsOneLoggingOfTheExercise():
    # A free workout that logged the same exercise twice: last time is the later of the two (by order).
    rows = lifts(1, D1, (80, 8), item=None, order=0) + lifts(1, D1, (90, 6), item=None, order=1)
    assert [s["weight"] for s in rules.lastFor(None, 12, rows)["sets"]] == [90.0]


def test_recentIsNewestFirst():
    rows = lifts(1, D1, (100, 8)) + lifts(2, D2, (105, 8)) + lifts(3, D3, (110, 8))
    assert [r["workoutId"] for r in rules.recent(rows, limit=2)] == [3, 2]


# ---- Suggestions (spec §5; plan decisions 14-18) ----

LB = {"units": "lb", "upperIncrement": 5.0, "lowerIncrement": 10.0}
KG = {"units": "kg", "upperIncrement": 2.5, "lowerIncrement": 5.0}


def item(measure="weight_reps", region="upper", sets=3, low=8, high=12, weight=135.0, unit="lb", seconds=None):
    return {"id": 500, "measure": measure, "region": region, "sets": sets, "repsMin": low, "repsMax": high,
            "targetWeight": weight, "targetUnit": unit if weight is not None else None, "targetSeconds": seconds}


def ramped(*sets, measure="weight_reps", region="upper", unit="lb"):
    """A ramp item: sets are (repsMin, repsMax, weight) triples."""
    ramp = [{"repsMin": lo, "repsMax": hi, "targetWeight": w} for lo, hi, w in sets]
    weighed = ramp[0]["targetWeight"] is not None
    return {"id": 500, "measure": measure, "region": region, "sets": len(ramp), "repsMin": None, "repsMax": None,
            "targetWeight": None, "targetUnit": unit if weighed else None, "targetSeconds": None, "ramp": ramp}


BENCH = ramped((10, 12, 135), (8, 10, 155), (6, 8, 175))


def logged(*pairs, unit="lb", warmFirst=None):
    """One workout's sets as (weight, reps); warmFirst puts a warm-up set before them."""
    sets = [row(1, D1, 0, weight=warmFirst, reps=10, warmup=True)] if warmFirst else []
    return sets + [row(1, D1, n, weight=w, reps=r, unit=unit) for n, (w, r) in enumerate(pairs, start=1)]


@pytest.mark.parametrize("value,unit,want", [
    (140, "lb", 140), (137.5, "lb", 140), (137.4, "lb", 135), (62.5, "kg", 62.5), (63.7, "kg", 62.5),
    (63.8, "kg", 65),
])
def test_roundToStep(value, unit, want):
    assert rules.roundToStep(value, unit) == want


def three(weight, reps, unit="lb", warm=None):
    sets = [row(1, D1, n, weight=weight, reps=r, unit=unit) for n, r in enumerate(reps, start=1)]
    return sets + ([row(1, D1, 9, weight=warm, reps=5, warmup=True)] if warm else [])


@pytest.mark.parametrize("name,it,sets,profile,want", [
    ("upper, lb", item(), three(135, [12, 12, 12]), LB, {"weight": 140.0, "unit": "lb"}),
    ("lower uses the lower step", item(region="lower", weight=185), three(185, [12, 12, 12]), LB,
     {"weight": 195.0, "unit": "lb"}),
    ("full uses the upper step", item(region="full"), three(135, [12, 12, 12]), LB, {"weight": 140.0, "unit": "lb"}),
    ("kg", item(weight=60, unit="kg"), three(60, [12, 12, 12], "kg"), KG, {"weight": 62.5, "unit": "kg"}),
    ("kg increment, lb target", item(), three(135, [12, 12, 12]), KG, {"weight": 140.0, "unit": "lb"}),
    ("lb increment, kg target", item(weight=60, unit="kg"), three(60, [12, 12, 12], "kg"), LB,
     {"weight": 62.5, "unit": "kg"}),
    ("kg sets, lb target", item(), three(62, [12, 12, 12], "kg"), LB, {"weight": 140.0, "unit": "lb"}),
    ("a small increment still steps up", item(), three(135, [12, 12, 12]), {**LB, "upperIncrement": 0.5},
     {"weight": 140.0, "unit": "lb"}),
    ("one set short of the top", item(), three(135, [12, 12, 11]), LB, None),
    ("a warm-up is not a working set", item(), three(135, [12, 12, 12], warm=95), LB,
     {"weight": 140.0, "unit": "lb"}),
    ("fewer working sets than planned", item(), three(135, [12, 12]), LB, None),
    ("below the target weight", item(), three(130, [12, 12, 12]), LB, None),
    ("no target: the lightest set is the base", item(weight=None),
     [row(1, D1, 1, weight=50, reps=12), row(1, D1, 2, weight=55, reps=12), row(1, D1, 3, weight=55, reps=12)],
     LB, {"weight": 55.0, "unit": "lb"}),
    ("over 2,000 is not proposed", item(weight=1998), three(1998, [12, 12, 12]), LB, None),
    ("reps, no weight: the range goes up 2", item("reps", weight=None), [row(1, D1, n, reps=12) for n in (1, 2, 3)],
     LB, {"repsMin": 10, "repsMax": 14}),
    ("reps at 100 stay", item("reps", weight=None, low=98, high=100), [row(1, D1, n, reps=100) for n in (1, 2, 3)],
     LB, None),
    ("reps with added weight step the weight", item("reps", weight=20),
     [row(1, D1, n, weight=20, reps=12) for n in (1, 2, 3)], LB, {"weight": 25.0, "unit": "lb"}),
    ("time: 10 s more", item("time", weight=None, low=None, high=None, seconds=30),
     [row(1, D1, n, seconds=s) for n, s in ((1, 30), (2, 35), (3, 31))], LB, {"seconds": 40}),
    ("time short of the target", item("time", weight=None, low=None, high=None, seconds=30),
     [row(1, D1, n, seconds=s) for n, s in ((1, 30), (2, 25), (3, 31))], LB, None),
    ("distance and time: none in part 1", item("distance_time", weight=None, low=None, high=None, sets=1),
     [row(1, D1, distance=5, dunit="km", seconds=1500)], LB, None),
])
def test_increase(name, it, sets, profile, want):
    assert rules.increase(it, sets, profile) == want, name


@pytest.mark.parametrize("values,want", [
    ([100, 105, 104, 105, 103], True),       # the last three never beat 105
    ([100, 105, 104, 106, 103], False),      # 106 beat it
    ([100, 100, 100], False),                # three workouts are not enough: nothing came before them
    ([100, 100, 100, 100], True),
    ([None, 100, 100, 100], False),          # nothing measurable before the three
])
def test_stalled(values, want):
    assert rules.stalled(values) is want


def test_lastImprovement():
    assert rules.lastImprovement([100, 105, 104, 106, 103]) == 3
    assert rules.lastImprovement([100, 100, 100]) == 0
    assert rules.lastImprovement([]) == -1


def test_bestValue():
    assert round(rules.bestValue("weight_reps", [row(1, D1, weight=100, reps=10, unit="kg")]), 2) == 133.33
    # No set of 12 reps or fewer: the heaviest set stands in.
    assert round(rules.bestValue("weight_reps", [row(1, D1, weight=100, reps=15, unit="kg")]), 2) == 100.0
    assert rules.bestValue("reps", [row(1, D1, reps=9), row(1, D1, 2, reps=11)]) == 11
    assert rules.bestValue("time", [row(1, D1, seconds=40, warmup=True)]) is None
    assert rules.bestValue("distance_time", [row(1, D1, distance=5, dunit="km")]) is None


def session(workout, day, reps, weight=135):
    return [row(workout, day, n, weight=weight, reps=r) for n, r in enumerate(reps, start=1)]


TOP = [12, 12, 12]
SHORT = [12, 11, 10]


def made(kind, basedOn, state="open", id=1, weight=None, unit=None):
    return {"id": id, "kind": kind, "basedOn": basedOn, "state": state, "weight": weight, "unit": unit,
            "repsMin": None, "repsMax": None, "seconds": None}


def test_aQualifyingWorkoutMakesAStepUp():
    withdraw, create = rules.suggestionFor(item(), session(1, D1, SHORT) + session(2, D2, TOP), LB, [])
    assert withdraw == []
    assert create == {"kind": "increase", "basedOn": 2, "weight": 140.0, "unit": "lb", "repsMin": None,
                      "repsMax": None, "seconds": None, "shift": None, "repsShift": None}


def test_theSameOpenStepUpIsKept():
    existing = [made("increase", 2, weight=140.0, unit="lb")]
    assert rules.suggestionFor(item(), session(2, D2, TOP), LB, existing) == ([], None)


def test_aNewerStepUpReplacesTheOpenOne():
    existing = [made("increase", 1, weight=140.0, unit="lb", id=7)]
    withdraw, create = rules.suggestionFor(item(weight=140), session(1, D1, TOP) + session(2, D2, TOP, 140), LB,
                                           existing)
    assert withdraw == [7] and create["basedOn"] == 2 and create["weight"] == 145.0


def test_aDismissedStepUpWaitsForAnotherQualifyingWorkout():
    existing = [made("increase", 2, state="dismissed", weight=140.0, unit="lb")]
    assert rules.suggestionFor(item(), session(2, D2, TOP), LB, existing) == ([], None)
    withdraw, create = rules.suggestionFor(item(), session(2, D2, TOP) + session(3, D3, TOP), LB, existing)
    assert withdraw == [] and create["basedOn"] == 3


def test_anAcceptedStepUpIsNotMadeAgain():
    # Review focus 1: the target is already 140 and the workout behind it was edited; nothing new for that workout.
    existing = [made("increase", 2, state="accepted", weight=140.0, unit="lb")]
    assert rules.suggestionFor(item(), session(2, D2, TOP, 140), LB, existing) == ([], None)


def test_aWorkoutThatNoLongerQualifiesWithdrawsTheOpenStepUp():
    existing = [made("increase", 2, weight=140.0, unit="lb", id=7)]
    assert rules.suggestionFor(item(), session(2, D2, SHORT), LB, existing) == ([7], None)
    # A newer workout that falls short: the step-up no longer holds either (plan decision 17).
    assert rules.suggestionFor(item(), session(2, D2, TOP) + session(3, D3, SHORT), LB, existing) == ([7], None)


def test_noHistoryLeftWithdrawsEverythingOpen():
    existing = [made("increase", None, id=7), made("stall", 1, state="dismissed", id=8)]
    assert rules.suggestionFor(item(), [], LB, existing) == ([7], None)


FLAT = [10, 9, 8]


def flat(n):
    return [r for w in range(1, n + 1) for r in session(w, date(2026, 10, w), FLAT)]


def test_threeFlatWorkoutsAfterABestMakeAStall():
    withdraw, create = rules.suggestionFor(item(), flat(4), LB, [])
    assert withdraw == [] and create["kind"] == "stall" and create["basedOn"] == 4
    assert rules.suggestionFor(item(), flat(3), LB, []) == ([], None)


def test_aStallIsMadeOnceUntilTheItemImproves():
    open_ = [made("stall", 4, id=9)]
    assert rules.suggestionFor(item(), flat(5), LB, open_) == ([], None)          # kept, not made again
    noted = [made("stall", 4, state="dismissed", id=9)]
    assert rules.suggestionFor(item(), flat(5), LB, noted) == ([], None)          # noted: nothing new
    better = flat(5) + session(6, date(2026, 10, 6), [12, 11, 10])
    later = better + [r for w in (7, 8, 9) for r in session(w, date(2026, 10, w), FLAT)]
    # Workout 6 improved; 7-9 brought nothing above it: a new stall.
    withdraw, create = rules.suggestionFor(item(), later, LB, noted)
    assert create["kind"] == "stall" and create["basedOn"] == 9


def test_aStallWhoseWorkoutWasDeletedStillCountsAsRaised():
    # Deleting a workout nulls a stall's basedOn; a noted stall must not come back as a new one, nor an open one go.
    noted = [made("stall", None, state="dismissed", id=9)]
    assert rules.suggestionFor(item(), flat(5), LB, noted) == ([], None)
    open_ = [made("stall", None, id=9)]
    assert rules.suggestionFor(item(), flat(5), LB, open_) == ([], None)


def test_aStepUpReplacesAnOpenStall():
    withdraw, create = rules.suggestionFor(item(), flat(4) + session(5, date(2026, 10, 5), TOP), LB,
                                           [made("stall", 4, id=9)])
    assert withdraw == [9] and create["kind"] == "increase"


# ---- Ramps (routine planning spec §1) ----

def test_setTargetsOfAPlainItemRepeatsItsTargets():
    assert rules.setTargets(item(sets=2)) == [{"repsMin": 8, "repsMax": 12, "weight": 135.0}] * 2


def test_setTargetsOfARampAreItsSets():
    assert rules.setTargets(BENCH) == [{"repsMin": 10, "repsMax": 12, "weight": 135},
                                       {"repsMin": 8, "repsMax": 10, "weight": 155},
                                       {"repsMin": 6, "repsMax": 8, "weight": 175}]


@pytest.mark.parametrize("name,it,sets,profile,want", [
    ("every set at its top: the whole ramp shifts", BENCH, logged((135, 12), (155, 10), (175, 8)), LB,
     {"shift": 5.0, "unit": "lb"}),
    ("heavier than planned still counts", BENCH, logged((140, 12), (155, 10), (180, 8)), LB,
     {"shift": 5.0, "unit": "lb"}),
    ("one set short of its own top", BENCH, logged((135, 12), (155, 9), (175, 8)), LB, None),
    ("one set under its own weight", BENCH, logged((135, 12), (150, 10), (175, 8)), LB, None),
    ("set n is the n-th working set: a warm-up before is not set 1", BENCH,
     logged((135, 12), (155, 10), (175, 8), warmFirst=95), LB, {"shift": 5.0, "unit": "lb"}),
    ("an extra working set is ignored", BENCH, logged((135, 12), (155, 10), (175, 8), (95, 3)), LB,
     {"shift": 5.0, "unit": "lb"}),
    ("fewer working sets than the ramp", BENCH, logged((135, 12), (155, 10)), LB, None),
    ("lower uses the lower step", ramped((10, 12, 185), (8, 10, 205), region="lower"),
     logged((185, 12), (205, 10)), LB, {"shift": 10.0, "unit": "lb"}),
    ("kg ramp, kg increment", ramped((10, 12, 60), (8, 10, 70), unit="kg"),
     logged((60, 12), (70, 10), unit="kg"), KG, {"shift": 2.5, "unit": "kg"}),
    ("lb ramp, kg increment: 2.5 kg is 5.5 lb, rounded to 5", BENCH, logged((135, 12), (155, 10), (175, 8)), KG,
     {"shift": 5.0, "unit": "lb"}),
    ("kg ramp, lb increment: 5 lb is 2.27 kg, rounded to 2.5", ramped((10, 12, 60), unit="kg"),
     logged((60, 12), unit="kg"), LB, {"shift": 2.5, "unit": "kg"}),
    ("a tiny increment is still one step", BENCH, logged((135, 12), (155, 10), (175, 8)),
     {**LB, "upperIncrement": 0.5}, {"shift": 5.0, "unit": "lb"}),
    ("no set goes past 2,000", ramped((1, 5, 1990), (1, 5, 1998)), logged((1990, 5), (1998, 5)), LB, None),
    ("a bodyweight ramp raises every range by 2", ramped((10, 12, None), (6, 8, None), measure="reps"),
     [row(1, D1, 1, reps=12), row(1, D1, 2, reps=8)], LB, {"repsShift": 2}),
    ("a bodyweight ramp never passes 100 reps", ramped((90, 99, None), (6, 8, None), measure="reps"),
     [row(1, D1, 1, reps=99), row(1, D1, 2, reps=8)], LB, None),
    ("a weighted reps ramp shifts its weights", ramped((8, 10, 20), (6, 8, 30), measure="reps"),
     [row(1, D1, 1, weight=20, reps=10), row(1, D1, 2, weight=30, reps=8)], LB, {"shift": 5.0, "unit": "lb"}),
])
def test_aRampsStepUp(name, it, sets, profile, want):
    assert rules.increase(it, sets, profile) == want, name


def test_aRampsStepUpIsMadeKeptAndReplacedLikeAnyOther():
    first = logged((135, 12), (155, 10), (175, 8))
    withdraw, create = rules.suggestionFor(BENCH, first, LB, [])
    assert withdraw == [] and create == {"kind": "increase", "basedOn": 1, "weight": None, "unit": "lb",
                                         "repsMin": None, "repsMax": None, "seconds": None, "shift": 5.0,
                                         "repsShift": None}
    kept = [{**create, "id": 4, "state": "open"}]
    assert rules.suggestionFor(BENCH, first, LB, kept) == ([], None)


def test_aStallOnARampIsJudgedByItsBestSet():
    def session(n, day, top):
        return [row(n, day, 1, weight=135, reps=12), row(n, day, 2, weight=155, reps=10),
                row(n, day, 3, weight=top, reps=8)]
    # Session 1's top set (185 × 8) is the best; the three after it never beat it. The last misses set 2's top
    # (155 × 9), so no step-up gets in first and the stall rule is what answers.
    workouts = session(1, D1, 185) + session(2, D2, 175) + session(3, D3, 175) + \
        [row(4, D4, 1, weight=135, reps=12), row(4, D4, 2, weight=155, reps=9), row(4, D4, 3, weight=175, reps=8)]
    withdraw, create = rules.suggestionFor(BENCH, workouts, LB, [])
    assert create["kind"] == "stall"


def history(workouts, exercises=(12, 13, 14), seed=5):
    """A long, varied history: each workout logs every exercise, some sets warm-ups, weights wandering."""
    rnd = random.Random(seed)
    rows = []
    for w in range(1, workouts + 1):
        day = date(2020, 1, 1) + timedelta(days=w // 2)
        for order, exercise in enumerate(exercises):
            for setNo in range(1, 4):
                rows.append(row(w, day, setNo, exercise=exercise, item=None, order=order,
                                weight=rnd.choice((95, 100, 105, 110, 100)), reps=rnd.choice((5, 8, 10, 12)),
                                warmup=setNo == 1 and rnd.random() < 0.3, created=w % 2))
    return rows


def bruteCrowns(workoutId, rows, measures, units):
    """crownsOf as milestone 3 wrote it: every comparison over all rows."""
    mine = [r for r in rows if r["workoutId"] == workoutId]
    if not mine:
        return []
    place = rules.when(mine[0])
    out = []
    for exerciseId in dict.fromkeys(r["exerciseId"] for r in sorted(mine, key=lambda r: (r["order"], r["setNo"]))):
        here = [r for r in mine if r["exerciseId"] == exerciseId]
        before = [r for r in rows if r["exerciseId"] == exerciseId and rules.when(r) < place]
        if not before:
            continue
        for kind in rules.RECORD_KINDS[measures[exerciseId]]:
            top, prior = rules._best(here, kind), rules._best(before, kind)
            if top is not None and prior is not None and top[0] > prior[0] + 1e-9:
                out.append({"exerciseId": exerciseId, **rules._recordJson(kind, top[1], units)})
    return out


def test_theIndexGivesTheSameCrownsAsComparingEveryRow():
    rows = history(120)
    measures = {12: "weight_reps", 13: "weight_reps", 14: "reps"}
    index = rules.CrownIndex(rows)
    for workoutId in range(1, 121):
        assert rules.crownsOf(workoutId, rows, measures, "lb", index) == bruteCrowns(workoutId, rows, measures, "lb")
        assert rules.crownsOf(workoutId, rows, measures, "kg") == bruteCrowns(workoutId, rows, measures, "kg")


def test_anEditedOldWorkoutIsStillJudgedOnlyAgainstWhatCameBefore():
    rows = (lifts(1, D1, (100, 5)) + lifts(2, D2, (110, 5), created=1) + lifts(3, D2, (120, 5), created=2))
    index = rules.CrownIndex(rows)
    assert [c["kind"] for c in rules.crownsOf(2, rows, {12: "weight_reps"}, "lb", index)] == ["heaviest", "e1rm"]


def test_yearsOfHistoryStayQuickOnToday():
    # Five years of four workouts a week, six exercises, four sets: ~25,000 rows, and no crown in the newest
    # workouts, so latestCrowns walks the whole history (the worst case).
    rows = history(1040, exercises=(12, 13, 14, 15, 16, 17))
    for r in rows:
        if r["workoutId"] > 1:
            r["weight"], r["reps"] = 50, 5
    measures = {e: "weight_reps" for e in (12, 13, 14, 15, 16, 17)}
    started = time.perf_counter()
    rules.latestCrowns(rows, measures, "lb")
    rules.recordsByExercise(rows, measures, "lb")
    elapsed = time.perf_counter() - started
    assert elapsed < 2.0


def test_aChartOverYearsOfOneExerciseStaysQuickAndNamesTheSameCrowns():
    rows = [r for r in history(1500, exercises=(12,)) if r["exerciseId"] == 12]
    started = time.perf_counter()
    points = rules.series(rows, "weight_reps", "lb")
    assert time.perf_counter() - started < 2.0
    measures = {12: "weight_reps"}
    for point in points[:200:7]:
        assert point["crowns"] == [c["kind"] for c in bruteCrowns(point["workoutId"], rows, measures, "lb")]
