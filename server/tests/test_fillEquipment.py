"""The one-off fill (facelift spec section 4): every account with no equipment gets all of it; the rest are left alone."""
import pytest

from conftest import loadModule
from fakes import FakeCursor


@pytest.fixture
def fill():
    return loadModule("prideFillEquipment")


def test_anAccountWithNoEquipmentGetsEveryPiece(fill):
    cur = FakeCursor(fetchall=[[{"UserID": 3}, {"UserID": 9}]])
    assert fill.fillMissing(cur) == 2
    rows = [p for _, p in cur.statements("INSERT INTO UserEquipment")]
    assert rows == [(3, w) for w in fill.catalog.EQUIPMENT] + [(9, w) for w in fill.catalog.EQUIPMENT]


def test_onlyAccountsWithNoRowsAreAsked(fill):
    cur = FakeCursor(fetchall=[[]])
    assert fill.fillMissing(cur) == 0
    sql = cur.executed[0][0]
    assert "LEFT JOIN UserEquipment" in sql and "IS NULL" in sql
    assert not cur.statements("INSERT INTO UserEquipment")


def test_aSecondRunFindsNobodyAndChangesNothing(fill):
    cur = FakeCursor(fetchall=[[]])
    assert fill.fillMissing(cur) == 0
    assert not cur.statements("INSERT")
