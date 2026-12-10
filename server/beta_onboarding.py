"""Invite-only beta self-registration (POST /api/auth/beta/signup, GET /beta/join).

An invite is a random token shown once; only its SHA-256 (`token_hash`) is stored.
Each invite binds one club, expires, and can be claimed once. The claim happens in
the same write transaction as the account insert, so a failed insert (for example a
duplicate email) rolls back and leaves the invite usable.
"""

from datetime import datetime, timezone
from pathlib import Path
import secrets
import sqlite3
import threading
import time

from fastapi import Depends, HTTPException
from fastapi.responses import FileResponse
from pydantic import Field, field_validator

INVITE_DETAIL = "Invite is invalid, expired or already used"
SIGNUP_SLOTS = 2
BUSY_DETAIL = "Server busy; try again later"
BUSY_HEADERS = {"Retry-After": "2"}


def init_schema(db):
    db.execute("""
        CREATE TABLE IF NOT EXISTS beta_invites (
            token_hash TEXT PRIMARY KEY,
            club_id INTEGER NOT NULL REFERENCES clubs(id),
            expires_at REAL NOT NULL,
            redeemed_at REAL,
            athlete_id INTEGER REFERENCES users(id)
        )
    """)


def install(app, h):
    class BetaSignup(h.StrictModel):
        invite: str = Field(min_length=43, max_length=43, pattern=r"^[A-Za-z0-9_-]{43}$")
        name: str = Field(min_length=1, max_length=100)
        email: str = Field(min_length=3, max_length=254)
        password: str = Field(min_length=8, max_length=1024)
        under_18: bool
        consent: bool = False

        _email = field_validator("email")(h.Login.valid_email.__func__)
        _name = field_validator("name")(h.NewUser.valid_name.__func__)

    signup_slots = threading.BoundedSemaphore(SIGNUP_SLOTS)

    def live_invite(db, token_digest, now):
        return db.execute(
            "SELECT club_id FROM beta_invites WHERE token_hash = ? AND redeemed_at IS NULL AND expires_at > ?",
            (token_digest, now)).fetchone()

    @app.get("/beta/join")
    def beta_join():
        return FileResponse(Path(__file__).with_name("static") / "beta_signup.html")

    @app.post("/api/auth/beta/signup", status_code=201)
    def beta_signup(body: BetaSignup, db=Depends(h.get_db)):
        # A valid invite always creates the account. Consent is recorded only for an adult who opts in;
        # otherwise the account waits for the existing staff consent gate before ordinary recording.
        digest = h.token_hash(body.invite)
        if live_invite(db, digest, time.time()) is None:
            raise HTTPException(403, INVITE_DETAIL)
        # Hash outside the write lock; the invite is rechecked before anything is written.
        if not signup_slots.acquire(blocking=False):
            raise HTTPException(503, BUSY_DETAIL, headers=BUSY_HEADERS)
        try:
            salt = secrets.token_bytes(16)
            password_digest = h.password_hash(body.password, salt)
        finally:
            signup_slots.release()
        db.execute("BEGIN IMMEDIATE")
        now = time.time()
        invite = live_invite(db, digest, now)
        if invite is None:
            db.rollback()
            raise HTTPException(403, INVITE_DETAIL)
        adult_consent = body.consent and not body.under_18
        at = datetime.fromtimestamp(now, timezone.utc).isoformat()
        try:
            cursor = db.execute(
                "INSERT INTO users(club_id, email, name, role, password_salt, password_hash, under_18, "
                "consent_recorded, consent_by, consent_at) VALUES (?, ?, ?, 'athlete', ?, ?, ?, ?, ?, ?)",
                (invite["club_id"], body.email, body.name, salt, password_digest, int(body.under_18),
                 int(adult_consent), body.name if adult_consent else None, at if adult_consent else None))
        except sqlite3.IntegrityError:
            db.rollback()
            raise HTTPException(409, "Email already exists") from None
        user_id = cursor.lastrowid
        claimed = db.execute(
            "UPDATE beta_invites SET redeemed_at = ?, athlete_id = ? "
            "WHERE token_hash = ? AND redeemed_at IS NULL AND expires_at > ?",
            (now, user_id, digest, now)).rowcount
        if claimed != 1:
            db.rollback()
            raise HTTPException(403, INVITE_DETAIL)
        h.audit(db, user_id, "beta_signup", user_id,
                {"club_id": invite["club_id"], "under_18": body.under_18, "consent_recorded": adult_consent})
        db.commit()
        return {"id": user_id, "name": body.name, "role": "athlete", "club_id": invite["club_id"]}
