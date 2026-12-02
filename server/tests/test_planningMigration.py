"""The one-off migration (routine planning spec §4): each step asks information_schema first, so a run on a database
that has it all changes nothing, and its new table is exactly schema.sql's."""
import pathlib
import re

import pytest

from conftest import loadModule
from fakes import FakeCursor

SCHEMA = (pathlib.Path(__file__).resolve().parent.parent / "schema.sql").read_text(encoding="utf-8")


@pytest.fixture
def migration():
    return loadModule("pridePlanningMigration")


def flat(sql):
    return " ".join(sql.split())


def test_aDatabaseWithoutAnyOfItRunsEveryStep(migration):
    cur = FakeCursor(fetchone=[{"n": 0}] * len(migration.STEPS))
    assert migration.migrate(cur) == [name for name, _, _ in migration.STEPS]
    ran = [sql for sql, _ in cur.executed if not sql.startswith("SELECT")]
    assert ran == [flat(sql) for _, _, sql in migration.STEPS]


def test_aSecondRunChangesNothing(migration):
    cur = FakeCursor(fetchone=[{"n": 1}] * len(migration.STEPS))
    assert migration.migrate(cur) == []
    assert all(sql.startswith("SELECT") for sql, _ in cur.executed)


def test_eachStepAsksInformationSchemaAboutItsOwnThing(migration):
    cur = FakeCursor(fetchone=[{"n": 1}] * len(migration.STEPS))
    migration.migrate(cur)
    asked = [params for sql, params in cur.executed]
    assert asked == [probe for _, probe, _ in migration.STEPS]
    assert all("information_schema" in sql and "TABLE_SCHEMA = DATABASE()" in sql for sql, _ in cur.executed)


def test_theNewTableIsSchemaSqls(migration):
    created = next(sql for name, _, sql in migration.STEPS if name == "RoutineItemSets")
    inSchema = re.search(r"CREATE TABLE RoutineItemSets \(.*?\n\)[^;]*;", SCHEMA, re.S).group(0)
    assert flat(created) == flat(inSchema.rstrip(";"))


def test_theColumnsMatchSchemaSql(migration):
    alters = " ".join(flat(sql) for name, _, sql in migration.STEPS if name != "RoutineItemSets")
    for piece in ("Schedule VARCHAR(8) NOT NULL DEFAULT 'rotation'", "CHECK (Schedule IN ('rotation', 'days'))",
                  "RoutineID INT NULL", "REFERENCES Routines (RoutineID) ON DELETE SET NULL",
                  "ProposedShift DECIMAL(6,2) NULL", "ProposedRepsShift TINYINT NULL",
                  "CHECK (ProposedShift IS NULL OR (ProposedShift > 0 AND ProposedShift <= 2000))",
                  "CHECK (ProposedRepsShift IS NULL OR ProposedRepsShift BETWEEN 1 AND 100)"):
        assert piece in alters, piece
        assert piece in flat(SCHEMA), piece
