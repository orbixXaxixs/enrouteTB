# SPDX-License-Identifier: GPL-3.0-or-later
"""Exercise the actual schema declarations and migrations against SQLite.

This supplements the Qt tests; it does not exercise QSqlDatabase or its driver.
"""
import pathlib
import re
import sqlite3

source = (pathlib.Path(__file__).resolve().parents[1] / "src/flightlog/FlightLogStorage.cpp").read_text()
columns = re.findall(r'\{"([^"]+)", "([^"]+)"\}',
                     source.split("constexpr ColumnDef flightColumns[] = {")[1].split("};")[0])
migrations = re.findall(r'run\(u"(ALTER TABLE flights ADD COLUMN [^"]+)"_s\)', source)
assert len(migrations) == 4, migrations
new_fields = "engineManualMinutes,engineStartMinutes,engineEndMinutes,launchMethod"

def create(db, cols):
    db.execute("CREATE TABLE flights (" + ", ".join(" ".join(c) for c in cols) + ")")

for old_version in (0, 1):
    with sqlite3.connect(":memory:") as db:
        create(db, columns[:-4])
        db.execute("PRAGMA user_version=" + str(old_version))
        db.execute("INSERT INTO flights(uuid,pilotName,landingCount) VALUES ('old','Pilot',1)")
        db.commit()
        with db:
            for statement in migrations:
                db.execute(statement)
            db.execute("PRAGMA user_version=2")
        assert db.execute("SELECT uuid,pilotName,landingCount," + new_fields + " FROM flights").fetchone() == (
            "old", "Pilot", 1, -1, -1, -1, "")
        assert [row[1] for row in db.execute("PRAGMA table_info(flights)")] == [c[0] for c in columns]
        db.execute("UPDATE flights SET engineManualMinutes=0,launchMethod='self' where uuid='old'")
        assert db.execute("SELECT engineManualMinutes,launchMethod FROM flights").fetchone() == (0, "self")

with sqlite3.connect(":memory:") as db:
    create(db, columns)
    db.execute("INSERT INTO flights(uuid) VALUES ('new')")
    assert db.execute("SELECT " + new_fields + " FROM flights").fetchone() == (-1, -1, -1, "")
print("SQLite v0/v1 migration and fresh schema: OK")
