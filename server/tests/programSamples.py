"""Rows the program routes read, in the order they ask for them, for tests to queue (fakes.FakeCursor)."""
from datetime import datetime
from decimal import Decimal

PROGRAM = {"ProgramID": 5, "Title": "Upper/Lower", "IsActive": 1, "StarterKey": "upperLower",
           "Schedule": "rotation", "UpdatedAt": datetime(2026, 11, 15, 9, 0)}
DAYS = [{"Weekday": 0, "RoutineID": None}, {"Weekday": 3, "RoutineID": None}]
ROUTINES = [{"RoutineID": 50, "Title": "Upper"}, {"RoutineID": 51, "Title": "Lower"}]
ITEM = {"ItemID": 500, "RoutineID": 50, "ExerciseID": 12, "Sets": 3, "RepsMin": 8, "RepsMax": 12,
        "TargetWeight": Decimal("135.00"), "TargetUnit": "lb", "TargetSeconds": None, "TargetDistance": None,
        "DistanceUnit": None, "RestSeconds": 90, "Note": None}
ITEMS = [ITEM]
SETS = []                       # RoutineItemSets rows for ITEMS: none, so ITEM is a plain item
ROWS = [{"ProgramID": 5, "Title": "Upper/Lower", "IsActive": 1, "StarterKey": "upperLower",
         "Schedule": "rotation", "UpdatedAt": datetime(2026, 11, 15, 9, 0), "RoutineCount": 2},
        {"ProgramID": 6, "Title": "Mine", "IsActive": 0, "StarterKey": None,
         "Schedule": "rotation", "UpdatedAt": datetime(2026, 11, 14, 9, 0), "RoutineCount": 0}]
ROW_DAYS = [{"ProgramID": 5, "Weekday": 0, "RoutineID": None}, {"ProgramID": 5, "Weekday": 3, "RoutineID": None}]
LOCK = {"UserID": 7}


def whole():
    """The four reads programJson makes after the program's row: days, routines, items, the items' ramp sets."""
    return [DAYS, ROUTINES, ITEMS, SETS]
