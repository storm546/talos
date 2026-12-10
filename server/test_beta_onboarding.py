"""Invite-only beta self-registration: claims, consent, duplicate handling and club isolation."""

import secrets
import threading
import time

import pytest

from server import main
from server.test_server import api, auth, template  # noqa: F401 (fixtures)


def make_club(path, name):
    with main.database(path) as db:
        return db.execute("INSERT INTO clubs(name) VALUES (?)", (name,)).lastrowid


def make_invite(path, club_id, lifetime=3600):
    token = secrets.token_urlsafe(32)
    with main.database(path) as db:
        db.execute("INSERT INTO beta_invites(token_hash, club_id, expires_at) VALUES (?, ?, ?)",
                   (main.token_hash(token), club_id, time.time() + lifetime))
    return token


def signup_body(token, **changes):
    return {"invite": token, "name": "Beta Athlete", "email": "beta@demo.test",
            "password": "long-password", "under_18": False, "consent": True, **changes}


@pytest.fixture
def beta_club(api):
    _, path = api
    return make_club(path, "Beta cohort")


def test_adult_signup_joins_invite_club_with_recorded_consent(api, beta_club, monkeypatch):
    client, path = api
    token = make_invite(path, beta_club)
    response = client.post("/api/auth/beta/signup", json=signup_body(token))
    assert response.status_code == 201
    assert set(response.json()) == {"id", "name", "role", "club_id"}
    assert response.json()["club_id"] == beta_club and response.json()["role"] == "athlete"
    with main.database(path) as db:
        user = db.execute("SELECT * FROM users WHERE email = 'beta@demo.test'").fetchone()
        invite = db.execute("SELECT redeemed_at, athlete_id FROM beta_invites").fetchone()
        dump = "\n".join(db.iterdump())
    assert user["club_id"] == beta_club and user["under_18"] == 0 and user["consent_recorded"] == 1
    assert invite["athlete_id"] == user["id"] and invite["redeemed_at"] is not None
    # Raw invite token and password must never reach the database (or the audit trail).
    assert token not in dump and "long-password" not in dump
    login = client.post("/api/auth/login", json={"email": "beta@demo.test", "password": "long-password"})
    assert login.status_code == 200 and login.json()["user"]["club_id"] == beta_club


def test_minor_signup_is_pending_consent(api, beta_club):
    client, path = api
    token = make_invite(path, beta_club)
    response = client.post("/api/auth/beta/signup", json=signup_body(token, under_18=True))
    assert response.status_code == 201
    with main.database(path) as db:
        user = db.execute("SELECT under_18, consent_recorded, consent_by FROM users WHERE email = 'beta@demo.test'").fetchone()
    assert user["under_18"] == 1 and user["consent_recorded"] == 0 and user["consent_by"] is None
    assert client.post("/api/auth/login", json={"email": "beta@demo.test", "password": "long-password"}).status_code == 200


def test_expired_and_used_invites_are_denied(api, beta_club):
    client, path = api
    expired = make_invite(path, beta_club, lifetime=-1)
    assert client.post("/api/auth/beta/signup", json=signup_body(expired)).status_code == 403
    token = make_invite(path, beta_club)
    assert client.post("/api/auth/beta/signup", json=signup_body(token)).status_code == 201
    second = client.post("/api/auth/beta/signup", json=signup_body(token, email="second@demo.test"))
    assert second.status_code == 403
    with main.database(path) as db:
        assert db.execute("SELECT COUNT(*) FROM users WHERE email = 'second@demo.test'").fetchone()[0] == 0


def test_unknown_and_malformed_tokens_are_rejected(api, beta_club):
    client, path = api
    assert client.post("/api/auth/beta/signup", json=signup_body(secrets.token_urlsafe(32))).status_code == 403
    assert client.post("/api/auth/beta/signup", json=signup_body("short")).status_code == 422


def test_duplicate_email_leaves_invite_usable(api, beta_club):
    client, path = api
    token = make_invite(path, beta_club)
    duplicate = client.post("/api/auth/beta/signup", json=signup_body(token, email="coach@demo.test"))
    assert duplicate.status_code == 409
    response = client.post("/api/auth/beta/signup", json=signup_body(token))
    assert response.status_code == 201


def test_declined_or_omitted_consent_still_creates_account_without_recording(api, beta_club):
    client, path = api
    token = make_invite(path, beta_club)
    declined = client.post("/api/auth/beta/signup", json=signup_body(token, consent=False))
    assert declined.status_code == 201
    omitted = signup_body(make_invite(path, beta_club), email="omitted@demo.test")
    del omitted["consent"]
    assert client.post("/api/auth/beta/signup", json=omitted).status_code == 201
    with main.database(path) as db:
        rows = db.execute("SELECT email, consent_recorded, consent_by FROM users WHERE email IN (?, ?)",
                          ("beta@demo.test", "omitted@demo.test")).fetchall()
    assert len(rows) == 2
    assert all(row["consent_recorded"] == 0 and row["consent_by"] is None for row in rows)


def test_invite_token_must_match_generated_character_pattern(api, beta_club):
    client, path = api
    token = make_invite(path, beta_club)
    assert client.post("/api/auth/beta/signup", json=signup_body("+" + token[1:])).status_code == 422
    assert client.post("/api/auth/beta/signup", json=signup_body(token[:-1] + " ")).status_code == 422
    assert client.post("/api/auth/beta/signup", json=signup_body(token)).status_code == 201


def test_beta_athlete_stays_out_of_competition_club(api, beta_club, auth):
    client, path = api
    token = make_invite(path, beta_club)
    created = client.post("/api/auth/beta/signup", json=signup_body(token)).json()
    response = client.get(f"/api/athletes/{created['id']}/summary", headers=auth("coach"))
    assert response.status_code == 404


def test_concurrent_claims_redeem_invite_once(api, beta_club):
    client, path = api
    token = make_invite(path, beta_club)
    results = []

    def attempt(index):
        results.append(client.post("/api/auth/beta/signup",
                                   json=signup_body(token, email=f"racer{index}@demo.test")).status_code)

    threads = [threading.Thread(target=attempt, args=(index,)) for index in range(4)]
    for thread in threads:
        thread.start()
    for thread in threads:
        thread.join()
    # Excess hashing requests may get 503 from the bounded semaphore; none of the losers claim the invite.
    assert results.count(201) == 1
    assert set(results) <= {201, 403, 503}
    with main.database(path) as db:
        assert db.execute("SELECT COUNT(*) FROM users WHERE club_id = ? AND role = 'athlete' AND email LIKE 'racer%'",
                          (beta_club,)).fetchone()[0] == 1
