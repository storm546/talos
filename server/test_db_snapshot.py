"""Exercise the same streaming CLI as the Compose recovery procedure."""
import os
from pathlib import Path
import sqlite3
import subprocess
import sys

import pytest

from server.main import database, init_db


def snapshot_command(operation, path, input_bytes=b""):
    return subprocess.run(
        [sys.executable, "-m", "server.db_snapshot", operation],
        cwd=Path(__file__).resolve().parents[1],
        env={**os.environ, "JUMPSCAN_DB": str(path)},
        input=input_bytes, capture_output=True,
    )


def test_backup_restores_committed_wal_data_over_existing_database(tmp_path):
    source, destination = tmp_path / "source.db", tmp_path / "destination.db"
    init_db(source)
    init_db(destination)
    with database(destination) as db:
        db.execute("INSERT INTO clubs(name) VALUES ('Old club')")
    with database(source) as db:
        db.execute("PRAGMA journal_mode=WAL")
        db.execute("INSERT INTO clubs(name) VALUES ('Restored club')")
        db.commit()
        snapshot = snapshot_command("backup", source)
    assert snapshot.returncode == 0, snapshot.stderr
    restore = snapshot_command("restore", destination, snapshot.stdout)
    assert restore.returncode == 0, restore.stderr
    with database(destination) as db:
        assert [row["name"] for row in db.execute("SELECT name FROM clubs")] == ["Restored club"]


@pytest.mark.parametrize("data", [b"", b"truncated backup", None])
def test_restore_rejects_bad_or_unrelated_database(tmp_path, data):
    destination = tmp_path / "destination.db"
    init_db(destination)
    with database(destination) as db:
        db.execute("INSERT INTO clubs(name) VALUES ('Keep me')")
    if data is None:
        other = tmp_path / "other.db"
        with sqlite3.connect(other) as db:
            db.execute("CREATE TABLE unrelated (id INTEGER)")
        data = other.read_bytes()
    assert snapshot_command("restore", destination, data).returncode != 0
    with database(destination) as db:
        assert db.execute("SELECT name FROM clubs").fetchone()["name"] == "Keep me"


def test_missing_backup_source_is_not_created(tmp_path):
    missing = tmp_path / "missing.db"
    result = snapshot_command("backup", missing)
    assert result.returncode != 0
    assert result.stdout == b""
    assert not missing.exists()
