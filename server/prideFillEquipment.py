"""Give every account that has no equipment all of it, once (facelift spec section 4).

Run once on plutus with the facelift's release:  cd /database/API && /database/venv/bin/python -m util.prideFillEquipment
Running it again finds nobody and changes nothing."""
import argparse

from . import prideCatalog as catalog, prideSession as session


def fillMissing(cur):
    cur.execute("SELECT u.UserID FROM Users u LEFT JOIN UserEquipment e ON e.UserID = u.UserID "
                "WHERE e.UserID IS NULL")
    uids = [row["UserID"] for row in cur.fetchall()]
    for uid in uids:
        for word in catalog.EQUIPMENT:
            cur.execute("INSERT INTO UserEquipment (UserID, Equipment) VALUES (%s, %s)", (uid, word))
    return len(uids)


def main(argv=None):
    argparse.ArgumentParser(description=__doc__.strip().splitlines()[0]).parse_args(argv)
    with session.database() as (conn, cur):
        filled = fillMissing(cur)
        conn.commit()
    print(f"filled {filled} account(s)")


if __name__ == "__main__":
    main()
