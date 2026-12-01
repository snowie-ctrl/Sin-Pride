"""Bring a live prideDB up to the routine planning spec (docs/superpowers/specs/2026-12-01-routine-planning-design.md
§4), once. schema.sql already has all of it for a new database.

Run on plutus before the server that needs it:  cd /database/API && /database/venv/bin/python -m util.pridePlanningMigration
Each step first asks information_schema whether it is already there, so a second run changes nothing. MySQL commits
each ALTER and CREATE by itself; a step that fails leaves the ones before it done, and running again finishes the rest."""
import argparse

from . import prideSession as session

TABLE_PROBE = ("SELECT COUNT(*) AS n FROM information_schema.TABLES WHERE TABLE_SCHEMA = DATABASE() "
               "AND TABLE_NAME = %s")
COLUMN_PROBE = ("SELECT COUNT(*) AS n FROM information_schema.COLUMNS WHERE TABLE_SCHEMA = DATABASE() "
                "AND TABLE_NAME = %s AND COLUMN_NAME = %s")

# (name, the probe's parameters, the statement). A one-element probe asks for a table, two for a column. The
# CREATE TABLE is schema.sql's, word for word (test_planningMigration checks it).
STEPS = [
    ("RoutineItemSets", ("RoutineItemSets",),
     """CREATE TABLE RoutineItemSets (
  ItemID INT NOT NULL,
  SetNo TINYINT NOT NULL,
  RepsMin TINYINT NOT NULL,
  RepsMax TINYINT NOT NULL,
  TargetWeight DECIMAL(6,2) NULL,
  PRIMARY KEY (ItemID, SetNo),
  CONSTRAINT ck_routineitemsets_no CHECK (SetNo BETWEEN 1 AND 20),
  CONSTRAINT ck_routineitemsets_repsmin CHECK (RepsMin BETWEEN 1 AND 100),
  CONSTRAINT ck_routineitemsets_repsmax CHECK (RepsMax BETWEEN 1 AND 100),
  CONSTRAINT ck_routineitemsets_range CHECK (RepsMin <= RepsMax),
  CONSTRAINT ck_routineitemsets_weight CHECK (TargetWeight IS NULL OR TargetWeight BETWEEN 0 AND 2000),
  CONSTRAINT fk_routineitemsets_item FOREIGN KEY (ItemID) REFERENCES RoutineItems (ItemID) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci"""),
    ("Programs.Schedule", ("Programs", "Schedule"),
     "ALTER TABLE Programs ADD COLUMN Schedule VARCHAR(8) NOT NULL DEFAULT 'rotation' AFTER StarterKey, "
     "ADD CONSTRAINT ck_programs_schedule CHECK (Schedule IN ('rotation', 'days'))"),
    ("ProgramDays.RoutineID", ("ProgramDays", "RoutineID"),
     "ALTER TABLE ProgramDays ADD COLUMN RoutineID INT NULL, ADD KEY ix_programdays_routine (RoutineID), "
     "ADD CONSTRAINT fk_programdays_routine FOREIGN KEY (RoutineID) REFERENCES Routines (RoutineID) "
     "ON DELETE SET NULL"),
    ("Suggestions.ProposedShift", ("Suggestions", "ProposedShift"),
     "ALTER TABLE Suggestions ADD COLUMN ProposedShift DECIMAL(6,2) NULL AFTER ProposedSeconds, "
     "ADD CONSTRAINT ck_suggestions_shift CHECK (ProposedShift IS NULL OR (ProposedShift > 0 AND "
     "ProposedShift <= 2000))"),
    ("Suggestions.ProposedRepsShift", ("Suggestions", "ProposedRepsShift"),
     "ALTER TABLE Suggestions ADD COLUMN ProposedRepsShift TINYINT NULL AFTER ProposedShift, "
     "ADD CONSTRAINT ck_suggestions_repsshift CHECK (ProposedRepsShift IS NULL OR ProposedRepsShift BETWEEN 1 AND 100)"),
]


def migrate(cur):
    """Runs every step not yet done, in order; returns the names of those it ran."""
    ran = []
    for name, probe, statement in STEPS:
        cur.execute(TABLE_PROBE if len(probe) == 1 else COLUMN_PROBE, probe)
        if cur.fetchone()["n"]:
            continue
        cur.execute(statement)
        ran.append(name)
    return ran


def main(argv=None):
    argparse.ArgumentParser(description=__doc__.strip().splitlines()[0]).parse_args(argv)
    with session.database() as (conn, cur):
        ran = migrate(cur)
        conn.commit()
    print("ran: " + ", ".join(ran) if ran else "nothing to do")


if __name__ == "__main__":
    main()
