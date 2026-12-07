"""Stream a Talos SQLite backup to stdout or restore one from stdin."""
import argparse
from contextlib import closing
import os
from pathlib import Path
import shutil
import sqlite3
import sys
import tempfile


def copy_database(source, destination):
    # Opening read-only also prevents a misspelled source path creating an empty database.
    with closing(sqlite3.connect(source.resolve().as_uri() + "?mode=ro", uri=True)) as src:
        src.execute("SELECT id, club_id, email FROM users LIMIT 0")
        src.execute("SELECT id, name FROM clubs LIMIT 0")
        if src.execute("PRAGMA quick_check").fetchall() != [("ok",)]:
            raise ValueError("SQLite integrity check failed")
        with closing(sqlite3.connect(destination)) as dst:
            src.backup(dst)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("operation", choices=("backup", "restore"))
    operation = parser.parse_args().operation
    database = Path(os.environ["JUMPSCAN_DB"])
    with tempfile.TemporaryDirectory() as directory:
        snapshot = Path(directory) / "snapshot.db"
        if operation == "backup":
            copy_database(database, snapshot)
            with snapshot.open("rb") as stream:
                shutil.copyfileobj(stream, sys.stdout.buffer)
        else:
            with snapshot.open("wb") as stream:
                shutil.copyfileobj(sys.stdin.buffer, stream)
            copy_database(snapshot, database)


if __name__ == "__main__":
    main()
