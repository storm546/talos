"""Athlete erasure from a native client: DELETE /api/me/data/session erases and revokes the calling bearer.

The legacy DELETE /api/me/data keeps its semantics: it erases data and leaves the token valid.
"""

from server import main
from server.test_server import METRICS, api, auth, template, user_id  # noqa: F401  (api, auth, template are pytest fixtures)


def _jump_count(path, athlete_id):
    with main.database(path) as db:
        return db.execute("SELECT COUNT(*) FROM jumps WHERE athlete_id = ?", (athlete_id,)).fetchone()[0]


def _login(client, account):
    response = client.post("/api/auth/login", json={"email": account + "@demo.test", "password": "demo1234"})
    assert response.status_code == 200, response.text
    return {"Authorization": "Bearer " + response.json()["token"]}


def test_session_erasure_returns_204_and_erases_athlete_data(api, auth):
    client, path = api
    athlete = user_id(path, "athlete1")
    headers = auth("athlete1")
    assert _jump_count(path, athlete) > 0

    response = client.delete("/api/me/data/session", headers=headers)

    assert response.status_code == 204
    assert _jump_count(path, athlete) == 0


def test_old_token_rejects_new_write_after_session_erasure(api, auth):
    client, path = api
    athlete = user_id(path, "athlete1")
    headers = auth("athlete1")

    assert client.delete("/api/me/data/session", headers=headers).status_code == 204
    before = _jump_count(path, athlete)

    assert client.get("/api/me", headers=headers).status_code == 401
    assert client.delete("/api/me/data", headers=headers).status_code == 401
    assert client.post("/api/jumps", json=METRICS, headers=headers).status_code == 401
    assert _jump_count(path, athlete) == before


def test_other_session_of_same_athlete_stays_usable(api, auth):
    client, _ = api
    revoked = auth("athlete1")
    other = _login(client, "athlete1")

    assert client.delete("/api/me/data/session", headers=revoked).status_code == 204

    assert client.get("/api/me", headers=other).status_code == 200
    assert client.delete("/api/me/data", headers=other).status_code == 204


def test_legacy_erasure_route_keeps_token(api, auth):
    client, _ = api
    headers = auth("athlete1")

    assert client.delete("/api/me/data", headers=headers).status_code == 204

    assert client.get("/api/me", headers=headers).status_code == 200


def test_coach_cannot_use_session_erasure_and_keeps_token(api, auth):
    client, _ = api
    headers = auth("coach")

    assert client.delete("/api/me/data/session", headers=headers).status_code == 403

    assert client.get("/api/me", headers=headers).status_code == 200


def test_demo_lock_refuses_session_erasure_before_any_change(api, auth, monkeypatch):
    client, path = api
    athlete = user_id(path, "athlete1")
    headers = auth("athlete1")
    before = _jump_count(path, athlete)
    monkeypatch.setenv("JUMPSCAN_DEMO_LOCK", "1")

    assert client.delete("/api/me/data/session", headers=headers).status_code == 403

    assert _jump_count(path, athlete) == before
    assert client.get("/api/me", headers=headers).status_code == 200
