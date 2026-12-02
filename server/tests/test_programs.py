"""Programs against docs/api.md and plan decisions 13, 14 and 15."""
import pytest
from conftest import UID
from programSamples import DAYS, ITEMS, LOCK, PROGRAM, ROUTINES, ROW_DAYS, ROWS, whole

A = "/api/pride"
WHOLE = {"id": 5, "title": "Upper/Lower", "active": True, "starterKey": "upperLower", "schedule": "rotation",
         "days": [{"weekday": 0, "routineId": None}, {"weekday": 3, "routineId": None}],
         "updatedAt": "2026-11-15T09:00:00Z",
         "routines": [{"id": 50, "title": "Upper", "items": [
             {"id": 500, "exerciseId": 12, "sets": 3, "repsMin": 8, "repsMax": 12, "targetWeight": 135.0,
              "targetUnit": "lb", "targetSeconds": None, "targetDistance": None, "distanceUnit": None,
              "restSeconds": 90, "note": None, "ramp": None}]},
                      {"id": 51, "title": "Lower", "items": []}]}


def test_programsNeedASession(anonUserClient):
    for method, path in (("get", "/programs"), ("post", "/programs"), ("get", "/programs/5"),
                         ("post", "/programs/5/activate"), ("put", "/programs/5/days")):
        assert getattr(anonUserClient, method)(f"{A}{path}").status_code == 401, path


def test_theListHasEachProgramsDaysAndRoutineCount(userClient, useDb):
    conn = useDb(fetchall=[ROWS, ROW_DAYS])
    data = userClient.get(f"{A}/programs").get_json()["data"]
    assert data == [{"id": 5, "title": "Upper/Lower", "active": True, "starterKey": "upperLower", "schedule": "rotation",
                     "days": [{"weekday": 0, "routineId": None}, {"weekday": 3, "routineId": None}], "routineCount": 2, "updatedAt": "2026-11-15T09:00:00Z"},
                    {"id": 6, "title": "Mine", "active": False, "starterKey": None, "schedule": "rotation", "days": [],
                     "routineCount": 0, "updatedAt": "2026-11-14T09:00:00Z"}]
    assert all(params == (UID,) for _, params in conn.cur.executed)
    assert conn.cur.executed[0][0].endswith("ORDER BY p.CreatedAt, p.ProgramID")


def test_aProgramComesWhole(userClient, useDb):
    conn = useDb(fetchone=[PROGRAM], fetchall=whole())
    assert userClient.get(f"{A}/programs/5").get_json()["data"] == WHOLE
    assert conn.cur.executed[0][1] == (5, UID)
    assert conn.cur.executed[-2][0].endswith("ORDER BY r.OrderIndex, r.RoutineID, i.OrderIndex, i.ItemID")


def test_someoneElsesProgramIs404(userClient, useDb):
    useDb(fetchone=[None])
    assert userClient.get(f"{A}/programs/5").status_code == 404


def test_aPersonsFirstProgramIsActive(userClient, useDb):
    conn = useDb(fetchone=[LOCK, {"n": 0}, PROGRAM], fetchall=whole(), lastrowids={"Programs": [5]})
    assert userClient.post(f"{A}/programs", json={"title": "  Upper/Lower "}).get_json()["data"]["id"] == 5
    assert conn.cur.statements("INSERT INTO Programs")[0][1] == (UID, "Upper/Lower", 1)
    assert conn.commits == 1


def test_aLaterProgramIsNotActive(userClient, useDb):
    conn = useDb(fetchone=[LOCK, {"n": 1}, PROGRAM], fetchall=whole(), lastrowids={"Programs": [6]})
    userClient.post(f"{A}/programs", json={"title": "Mine"})
    assert conn.cur.statements("INSERT INTO Programs")[0][1] == (UID, "Mine", 0)


def test_the21stProgramIsRefused(userClient, useDb):
    conn = useDb(fetchone=[LOCK, {"n": 20}])
    answer = userClient.post(f"{A}/programs", json={"title": "One more"})
    assert answer.status_code == 409 and answer.get_json()["status"] == "limit"
    assert not conn.cur.statements("INSERT")


def test_aBlankTitleIsRefusedBeforeTheDatabase(userClient):
    answer = userClient.post(f"{A}/programs", json={"title": "  "})
    assert answer.status_code == 400 and answer.get_json()["field"] == "title"


def test_renaming(userClient, useDb):
    conn = useDb(fetchone=[PROGRAM, PROGRAM], fetchall=whole())
    assert userClient.put(f"{A}/programs/5", json={"title": "UL"}).status_code == 200
    assert conn.cur.statements("UPDATE Programs SET Title")[0][1] == ("UL", 5, UID)


def test_duplicatingCopiesDaysRoutinesAndItemsInactive(userClient, useDb):
    conn = useDb(fetchone=[LOCK, {"n": 1}, PROGRAM, {**PROGRAM, "ProgramID": 6, "IsActive": 0}],
                 fetchall=[ROUTINES, *whole()], lastrowids={"Programs": [6], "Routines": [60, 61]})
    data = userClient.post(f"{A}/programs/5/duplicate").get_json()["data"]
    assert data["id"] == 6
    assert conn.cur.statements("INSERT INTO Programs")[0][1] == (UID, "Upper/Lower copy", 0, "upperLower", "rotation")
    assert conn.cur.statements("INSERT INTO ProgramDays")[0][1] == (6, 5)
    assert [p for _, p in conn.cur.statements("INSERT INTO Routines")] == [(6, "Upper", 0), (6, "Lower", 1)]
    assert [p for _, p in conn.cur.statements("INSERT INTO RoutineItems")] == [(60, 50), (61, 51)]
    copied = conn.cur.statements("INSERT INTO RoutineItemSets")
    assert [p for _, p in copied] == [(60, 50), (61, 51)]
    assert "n.OrderIndex = o.OrderIndex AND n.ExerciseID = o.ExerciseID" in copied[0][0]


def test_aDuplicatesTitleIsCutTo60(userClient, useDb):
    conn = useDb(fetchone=[LOCK, {"n": 1}, {**PROGRAM, "Title": "x" * 60}, PROGRAM],
                 fetchall=[[], *whole()], lastrowids={"Programs": [6]})
    userClient.post(f"{A}/programs/5/duplicate")
    assert conn.cur.statements("INSERT INTO Programs")[0][1][1] == "x" * 55 + " copy"


def test_deletingAnswersTheList(userClient, useDb):
    conn = useDb(fetchone=[LOCK, PROGRAM], fetchall=[ROWS[1:], []])
    data = userClient.delete(f"{A}/programs/5").get_json()["data"]
    assert [p["id"] for p in data] == [6]
    assert conn.cur.statements("DELETE FROM Programs")[0][1] == (5, UID)


def test_activatingLeavesOnlyOneActive(userClient, useDb):
    conn = useDb(fetchone=[LOCK, PROGRAM], fetchall=[ROWS, ROW_DAYS])
    userClient.post(f"{A}/programs/6/activate")
    assert conn.cur.statements("UPDATE Programs SET IsActive")[0] == (
        "UPDATE Programs SET IsActive = (ProgramID = %s) WHERE UserID = %s", (6, UID))


def test_settingTheDaysReplacesThem(userClient, useDb):
    conn = useDb(fetchone=[PROGRAM, PROGRAM], fetchall=[[], *whole()])
    userClient.put(f"{A}/programs/5/days", json={"days": [4, 0]})
    assert conn.cur.statements("DELETE FROM ProgramDays")[0][1] == (5,)
    assert [p for _, p in conn.cur.statements("INSERT INTO ProgramDays")] == [(5, 0, None), (5, 4, None)]
    assert conn.cur.statements("UPDATE Programs SET UpdatedAt")


def test_badDaysAreRefusedNamingDays(userClient, useDb):
    conn = useDb(fetchone=[PROGRAM])
    answer = userClient.put(f"{A}/programs/5/days", json={"days": [7]})
    assert answer.status_code == 400 and answer.get_json()["field"] == "days"
    assert not conn.cur.statements("DELETE")


SET_DAYS = {**PROGRAM, "Schedule": "days"}
UL_ROWS = [{"Weekday": 0, "RoutineID": 50}, {"Weekday": 1, "RoutineID": 51}, {"Weekday": 2, "RoutineID": None},
           {"Weekday": 3, "RoutineID": 50}]


def test_aSetDaysProgramShowsOnlyItsAssignedDays(userClient, useDb):
    useDb(fetchone=[SET_DAYS], fetchall=[UL_ROWS, ROUTINES, ITEMS, []])
    data = userClient.get(f"{A}/programs/5").get_json()["data"]
    assert data["schedule"] == "days"
    assert data["days"] == [{"weekday": 0, "routineId": 50}, {"weekday": 1, "routineId": 51},
                            {"weekday": 3, "routineId": 50}]


def test_switchingToSetDaysFillsThePlannedDaysInRotationOrder(userClient, useDb):
    conn = useDb(fetchone=[PROGRAM, SET_DAYS],
                 fetchall=[[{"RoutineID": 50}, {"RoutineID": 51}],
                           [{"Weekday": 0, "RoutineID": None}, {"Weekday": 1, "RoutineID": None},
                            {"Weekday": 3, "RoutineID": None}, {"Weekday": 4, "RoutineID": None}],
                           *whole()])
    assert userClient.put(f"{A}/programs/5/schedule", json={"schedule": "days"}).status_code == 200
    assert [p for _, p in conn.cur.statements("INSERT INTO ProgramDays")] == [
        (5, 0, 50), (5, 1, 51), (5, 3, 50), (5, 4, 51)]
    assert conn.cur.statements("UPDATE Programs SET Schedule")[0][1] == ("days", 5)
    assert conn.cur.statements("UPDATE Programs SET UpdatedAt")


def test_switchingBackKeepsTheDaysAndTheirRoutines(userClient, useDb):
    conn = useDb(fetchone=[SET_DAYS, PROGRAM], fetchall=[[{"RoutineID": 50}, {"RoutineID": 51}], UL_ROWS, *whole()])
    userClient.put(f"{A}/programs/5/schedule", json={"schedule": "rotation"})
    assert not conn.cur.statements("DELETE FROM ProgramDays") and not conn.cur.statements("INSERT INTO ProgramDays")
    assert conn.cur.statements("UPDATE Programs SET Schedule")[0][1] == ("rotation", 5)


def test_switchingToSetDaysAgainRestoresWhatWasStored(userClient, useDb):
    stored = [{"Weekday": 0, "RoutineID": 51}, {"Weekday": 2, "RoutineID": None}, {"Weekday": 4, "RoutineID": 50}]
    conn = useDb(fetchone=[PROGRAM, SET_DAYS], fetchall=[[{"RoutineID": 50}, {"RoutineID": 51}], stored, *whole()])
    userClient.put(f"{A}/programs/5/schedule", json={"schedule": "days"})
    assert [p for _, p in conn.cur.statements("INSERT INTO ProgramDays")] == [(5, 0, 51), (5, 2, None), (5, 4, 50)]


def test_sendingTheDaysReplacesThem(userClient, useDb):
    conn = useDb(fetchone=[PROGRAM, SET_DAYS], fetchall=[[{"RoutineID": 50}, {"RoutineID": 51}], UL_ROWS, *whole()])
    days = [{"weekday": 5, "routineId": 51}, {"weekday": 0, "routineId": 50}]
    userClient.put(f"{A}/programs/5/schedule", json={"schedule": "days", "days": days})
    assert conn.cur.statements("DELETE FROM ProgramDays")[0][1] == (5,)
    assert [p for _, p in conn.cur.statements("INSERT INTO ProgramDays")] == [(5, 0, 50), (5, 5, 51)]


def test_aRotationsDaysCanComeWithTheSwitch(userClient, useDb):
    conn = useDb(fetchone=[SET_DAYS, PROGRAM], fetchall=[[{"RoutineID": 50}], UL_ROWS, *whole()])
    userClient.put(f"{A}/programs/5/schedule", json={"schedule": "rotation", "days": [4, 2]})
    assert [p for _, p in conn.cur.statements("INSERT INTO ProgramDays")] == [(5, 2, None), (5, 4, None)]


@pytest.mark.parametrize("body,field", [
    ({"schedule": "weekly"}, "schedule"), ({}, "schedule"),
    ({"schedule": "days", "days": [{"weekday": 0, "routineId": 99}]}, "days"),
    ({"schedule": "days", "days": [0, 1]}, "days"),
    ({"schedule": "rotation", "days": [{"weekday": 0, "routineId": 50}]}, "days"),
])
def test_aBadScheduleIsRefusedNamingTheField(userClient, useDb, body, field):
    conn = useDb(fetchone=[PROGRAM], fetchall=[[{"RoutineID": 50}], UL_ROWS])
    answer = userClient.put(f"{A}/programs/5/schedule", json=body)
    assert answer.status_code == 400 and answer.get_json()["field"] == field
    assert not conn.cur.statements("UPDATE") and not conn.cur.statements("DELETE")


def test_someoneElsesScheduleIs404(userClient, useDb):
    useDb(fetchone=[None])
    assert userClient.put(f"{A}/programs/5/schedule", json={"schedule": "days"}).status_code == 404


def test_aSetDaysProgramsDaysGoThroughTheSchedule(userClient, useDb):
    conn = useDb(fetchone=[SET_DAYS])
    answer = userClient.put(f"{A}/programs/5/days", json={"days": [0, 2]})
    assert answer.status_code == 400 and answer.get_json()["field"] == "schedule"
    assert not conn.cur.statements("DELETE")


def test_newPlannedDaysKeepTheRoutinesStoredOnDaysThatStay(userClient, useDb):
    conn = useDb(fetchone=[PROGRAM, PROGRAM], fetchall=[[{"Weekday": 0, "RoutineID": 50},
                                                        {"Weekday": 3, "RoutineID": 51}], *whole()])
    userClient.put(f"{A}/programs/5/days", json={"days": [4, 0]})
    assert [p for _, p in conn.cur.statements("INSERT INTO ProgramDays")] == [(5, 0, 50), (5, 4, None)]


def test_aDuplicateKeepsTheScheduleAndPointsItsDaysAtItsOwnRoutines(userClient, useDb):
    conn = useDb(fetchone=[LOCK, {"n": 1}, SET_DAYS, {**SET_DAYS, "ProgramID": 6, "IsActive": 0}],
                 fetchall=[ROUTINES, *whole()], lastrowids={"Programs": [6], "Routines": [60, 61]})
    userClient.post(f"{A}/programs/5/duplicate")
    assert conn.cur.statements("INSERT INTO Programs")[0][1][-1] == "days"
    sql, params = conn.cur.statements("INSERT INTO ProgramDays")[0]
    assert "RoutineID" in sql and params == (6, 5)
    remapped = [p for _, p in conn.cur.statements("UPDATE ProgramDays SET RoutineID")]
    assert remapped == [(60, 6, 50), (61, 6, 51)]
