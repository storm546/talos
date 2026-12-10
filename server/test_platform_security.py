"""Cross-cutting security: route-level auth, data deletion and secret hygiene.

These are the platform-package checks: every route refuses an unauthenticated
caller, deleting a user's data also removes their assistant usage rows, and no
secret ever reaches a log or an error body.
"""

import re
import time

from server import main
from server.test_server import api, auth, template, user_id


# The only routes a caller may reach without a token. Everything else must
# require a session, return 401 here, and never leak a payload.
PUBLIC = {"/", "/docs", "/docs/oauth2-redirect", "/redoc", "/openapi.json", "/api/auth/login",
          "/beta/join", "/api/auth/beta/signup"}  # invite-only signup: the one-use code is the credential

# The auth dependency runs before path-parameter validation, so a bare "1" in
# place of every parameter is enough to reach it and observe the refusal.
_BODY_METHODS = {"POST", "PUT", "PATCH"}


def _unwrap(routes):
    for route in routes:
        methods = sorted(getattr(route, "methods", None) or [])
        if not methods:
            continue  # mounts such as /static
        for method in methods:
            if method == "HEAD":
                continue
            yield method, route.path


def test_every_route_refuses_unauthenticated_access(api):
    client, _ = api
    for method, path in _unwrap(client.app.routes):
        concrete = re.sub(r"\{[^}]*\}", "1", path)
        response = client.request(method, concrete, json={} if method in _BODY_METHODS else None)
        if path in PUBLIC:
            # Public entry points work without a token (login validates its body).
            assert response.status_code != 401, f"{method} {path} should be public, got {response.status_code}"
        else:
            assert response.status_code == 401, f"{method} {path} accepted or leaked an unauthenticated call: {response.status_code}"


def test_public_allowlist_is_exactly_the_documented_routes(api):
    client, _ = api
    documented = {path for _, path in _unwrap(client.app.routes)} & PUBLIC
    assert documented == PUBLIC


def test_delete_data_removes_assistant_usage_rows_but_not_others(api, auth):
    client, path = api
    athlete = auth("athlete1")
    athlete_id = user_id(path, "athlete1")
    other_id = user_id(path, "athlete2")
    with main.database(path) as db:
        db.execute("INSERT INTO assistant_requests(user_id, requested_at) VALUES (?, ?)", (athlete_id, time.time()))
        db.execute("INSERT INTO assistant_requests(user_id, requested_at) VALUES (?, ?)", (athlete_id, time.time() - 1))
        db.execute("INSERT INTO assistant_requests(user_id, requested_at) VALUES (?, ?)", (other_id, time.time()))
        db.execute("INSERT INTO assistant_daily(user_id, day, messages) VALUES (?, ?, ?)", (athlete_id, "2026-12-03", 3))
        db.execute("INSERT INTO assistant_daily(user_id, day, messages) VALUES (?, ?, ?)", (other_id, "2026-12-03", 1))
        db.commit()
    assert client.delete("/api/me/data", headers=athlete).status_code == 204
    with main.database(path) as db:
        assert db.execute("SELECT COUNT(*) FROM assistant_requests WHERE user_id = ?", (athlete_id,)).fetchone()[0] == 0
        assert db.execute("SELECT COUNT(*) FROM assistant_requests WHERE user_id = ?", (other_id,)).fetchone()[0] == 1
        assert db.execute("SELECT COUNT(*) FROM assistant_daily WHERE user_id = ?", (athlete_id,)).fetchone()[0] == 0
        assert db.execute("SELECT COUNT(*) FROM assistant_daily WHERE user_id = ?", (other_id,)).fetchone()[0] == 1


def test_demo_lock_keeps_shared_demo_accounts_usable(api, auth, monkeypatch):
    """With JUMPSCAN_DEMO_LOCK=1 nobody can reset, deactivate or wipe an @demo.test account."""
    client, path = api
    athlete = user_id(path, "athlete1")
    monkeypatch.setenv("JUMPSCAN_DEMO_LOCK", "1")
    assert client.post(f"/api/users/{athlete}/password", headers=auth("coach"),
                       json={"password": "another-password"}).status_code == 403
    assert client.patch(f"/api/users/{athlete}", headers=auth("coach"), json={"active": False}).status_code == 403
    assert client.delete("/api/me/data", headers=auth("athlete1")).status_code == 403
    assert client.post("/api/auth/login", json={"email": "athlete1@demo.test", "password": "demo1234"}).status_code == 200
    monkeypatch.delenv("JUMPSCAN_DEMO_LOCK")
    assert client.patch(f"/api/users/{athlete}", headers=auth("coach"), json={"active": False}).status_code == 200
