"""Idempotency keys outlive bulk erasure; they contain no record data or original client IDs.

A receipt and the corresponding POST commit together. Ordinary retries still return the live record. Erasure marks
accepted keys permanently for the account because mobile queues do not expire. This cannot identify an unsent POST,
a request without a client ID, a date-keyed PUT, or rows that were already deleted before the migration.
"""

import hashlib
import re


class CodedWriteError(Exception):
    def __init__(self, status, code, detail):
        self.status, self.code, self.detail = status, code, detail


def digest(athlete_id, family, client_id):
    return hashlib.sha256(f"{athlete_id}\0{family}\0{client_id}".encode()).digest()


def food_copy_id(client_id):
    match = re.fullmatch(r"([A-Za-z0-9_-]{1,100}):[0-9]+", client_id)
    return match[1] if match else None


def init_schema(db):
    # Take the writer lock before checking the schema so two workers cannot race the one-time backfill.
    if not db.in_transaction:
        db.execute("BEGIN IMMEDIATE")
    if db.execute("SELECT 1 FROM sqlite_master WHERE type='table' AND name='offline_receipts'").fetchone():
        return
    db.execute("""CREATE TABLE offline_receipts (
        athlete_id INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE,
        digest BLOB NOT NULL,
        erased INTEGER NOT NULL DEFAULT 0,
        PRIMARY KEY (athlete_id, digest)
    ) WITHOUT ROWID""")

    def existing_keys():
        for family in ("jumps", "form_sets", "set_logs", "workouts", "training_sessions", "measurements", "food_logs"):
            # Older schemas may predate the record family or its client IDs.
            if not any(row[1] == "client_id" for row in db.execute(f"PRAGMA table_info({family})")):
                continue
            for athlete_id, client_id in db.execute(f"SELECT athlete_id, client_id FROM {family} WHERE client_id IS NOT NULL"):
                yield athlete_id, digest(athlete_id, family, client_id)
                # Previously, the only copy receipt was a row with an ID of the form request-id:index.
                if family == "food_logs" and (copy_id := food_copy_id(client_id)):
                    yield athlete_id, digest(athlete_id, "food_copy", copy_id)

    db.executemany("INSERT OR IGNORE INTO offline_receipts(athlete_id, digest) VALUES (?, ?)", existing_keys())


def accept(db, athlete_id, family, client_id):
    """Call inside the writer transaction. Failed requests must roll back this reservation."""
    key = (athlete_id, digest(athlete_id, family, client_id))
    inserted = db.execute("INSERT INTO offline_receipts(athlete_id, digest) VALUES (?, ?) ON CONFLICT DO NOTHING", key)
    if not inserted.rowcount and db.execute(
            "SELECT erased FROM offline_receipts WHERE athlete_id = ? AND digest = ?", key).fetchone()[0]:
        raise CodedWriteError(409, "erased_client_id", "This record was erased and cannot be restored by retrying.")
