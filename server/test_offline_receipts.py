"""Food and training receipts keep accepted retries from restoring erased data."""

from concurrent.futures import ThreadPoolExecutor
from datetime import date
from threading import Barrier

from server import main, readiness_api, training_nutrition_api
from server.test_server import api, auth, template, user_id  # noqa: F401 (fixtures)
from server.test_training_nutrition_api import day


def food(client_id, on_day=None):
    return {"day": on_day or day(), "meal": "snack", "label": "Fixture", "kcal": 23, "client_id": client_id}


def training(client_id):
    return {"day": day(), "kind": "conditioning", "minutes": 23, "rpe": 7, "client_id": client_id}


def assert_erased(response):
    assert response.status_code == 409, response.text
    assert response.json()["code"] == "erased_client_id"


def test_late_retry_bulk_erasure_and_account_scope(api, auth, monkeypatch):
    client, path = api
    # Deliberately reuse one opaque key: each record family has its own idempotency namespace.
    key = "same-client-id"
    athlete = auth("athlete1")
    other = auth("athlete2")
    token = client.post("/api/auth/login", json={"email": "athlete1@demo.test", "password": "demo1234"}).json()["token"]
    browser = {"Authorization": "Bearer " + token}
    requests = {
        "/api/training-sessions": training(key),
        "/api/food-logs": food(key),
        "/api/food-logs/copy": {"from_day": day(), "to_day": day(-1), "client_id": key},
    }
    for route, body in requests.items():
        first = client.post(route, json=body, headers=athlete)
        assert first.status_code == 201, (route, first.text)
        with monkeypatch.context() as later:
            later.setattr(readiness_api, "utc_today", lambda: date.fromisoformat(day(31)))
            later.setattr(training_nutrition_api, "utc_today", readiness_api.utc_today)
            retry = client.post(route, json=body, headers=athlete)
            assert retry.status_code == 200 and retry.json() == first.json(), (route, retry.text)
            new_key = client.post(route, json={**body, "client_id": "unseen"}, headers=athlete)
            assert new_key.status_code == 422, (route, new_key.text)

    their_entry = client.post("/api/food-logs", json=food(key), headers=other)
    assert their_entry.status_code == 201
    assert client.delete("/api/me/data", headers=browser).status_code == 204
    assert client.delete("/api/me/data", headers=browser).status_code == 204
    for route, body in requests.items():
        assert_erased(client.post(route, json=body, headers=athlete))
    exported = client.get("/api/me/export", headers=browser).json()
    assert exported["food_logs"] == []
    assert exported["training_sessions"] == []
    assert client.post("/api/food-logs", json=food(key), headers=other).json() == their_entry.json()
    assert client.post("/api/food-logs", json=food("new"), headers=athlete).status_code == 201
    with main.database(path) as db:
        erased = db.execute("SELECT digest FROM offline_receipts WHERE athlete_id=? AND erased=1",
                            (user_id(path, "athlete1"),)).fetchall()
        assert len(erased) == len(requests)
        assert all(isinstance(row[0], bytes) and len(row[0]) == 32 for row in erased)


def test_single_delete_rejects_replay_and_copy_can_retry_partially(api, auth):
    client, _ = api
    athlete = auth("athlete1")
    source_day = day(-11)
    entry, session = food("individual-food", source_day), training("individual-session")
    entry_id = client.post("/api/food-logs", json=entry, headers=athlete).json()["id"]
    session_id = client.post("/api/training-sessions", json=session, headers=athlete).json()["id"]
    assert client.post("/api/food-logs", json=food("second-food", source_day), headers=athlete).status_code == 201
    ordinary = client.post("/api/food-logs", json=food("copy-id:note", day(-1)), headers=athlete)
    assert ordinary.status_code == 201
    copy = {"from_day": source_day, "to_day": day(-1), "client_id": "copy-id"}
    accepted = client.post("/api/food-logs/copy", json=copy, headers=athlete)
    assert accepted.status_code == 201
    copies = accepted.json()
    assert len(copies) >= 2
    assert client.delete(f"/api/food-logs/{entry_id}", headers=athlete).status_code == 204
    assert client.delete(f"/api/training-sessions/{session_id}", headers=athlete).status_code == 204
    assert_erased(client.post("/api/food-logs", json=entry, headers=athlete))
    assert_erased(client.post("/api/training-sessions", json=session, headers=athlete))
    assert client.delete(f"/api/food-logs/{copies[0]['id']}", headers=athlete).status_code == 204
    retry = client.post("/api/food-logs/copy", json=copy, headers=athlete)
    assert retry.status_code == 200 and retry.json() == copies[1:]
    for row in copies[1:]:
        assert client.delete(f"/api/food-logs/{row['id']}", headers=athlete).status_code == 204
    assert_erased(client.post("/api/food-logs/copy", json=copy, headers=athlete))
    assert client.delete(f"/api/food-logs/{ordinary.json()['id']}", headers=athlete).status_code == 204
    assert_erased(client.post("/api/food-logs/copy", json=copy, headers=athlete))


def test_batch_rollback_and_unaccepted_keys_remain_usable(api, auth):
    client, _ = api
    athlete = auth("athlete1")
    failed = {"from_day": day(-25), "to_day": day(-1), "client_id": "empty-copy"}
    assert client.post("/api/food-logs/copy", headers=athlete, json=failed).json()["code"] == "nothing_to_copy"
    assert client.post("/api/food-logs/batch", headers=athlete, json={"entries": [food("old")]}).status_code == 201
    assert client.delete("/api/me/data", headers=athlete).status_code == 204
    assert_erased(client.post("/api/food-logs/batch", headers=athlete, json={"entries": [food("fresh"), food("old")]}))
    assert client.get("/api/me/export", headers=athlete).json()["food_logs"] == []
    assert client.delete("/api/me/data", headers=athlete).status_code == 204
    assert client.post("/api/food-logs", headers=athlete, json=food("fresh")).status_code == 201
    assert client.post("/api/food-logs/copy", headers=athlete, json={**failed, "from_day": day()}).status_code == 201


def test_receipts_migrate_existing_rows_and_survive_restart(api, auth):
    client, path = api
    athlete = auth("athlete1")
    requests = {
        "/api/training-sessions": training("legacy"),
        "/api/food-logs": food("legacy"),
        "/api/food-logs/copy": {"from_day": day(), "to_day": day(-1), "client_id": "legacy"},
    }
    for route, body in requests.items():
        assert client.post(route, headers=athlete, json=body).status_code == 201
    with main.database(path) as db:
        db.execute("DROP TABLE offline_receipts")  # snapshot the pre-migration schema, retaining legacy logs
    main.init_db(path)
    assert client.delete("/api/me/data", headers=athlete).status_code == 204
    main.init_db(path)
    for route, body in requests.items():
        assert_erased(client.post(route, headers=athlete, json=body))


def test_concurrent_duplicate_and_erase_leave_no_record(api, auth):
    client, _ = api
    athlete = auth("athlete1")
    old = food("delayed")
    assert client.post("/api/food-logs", headers=athlete, json=old).status_code == 201
    ready = Barrier(2)

    def retry():
        ready.wait(timeout=5)
        return client.post("/api/food-logs", headers=athlete, json=old)

    with ThreadPoolExecutor(max_workers=1) as pool:
        future = pool.submit(retry)
        ready.wait(timeout=5)
        assert client.delete("/api/me/data", headers=athlete).status_code == 204
        assert future.result().status_code in (200, 409)
    assert client.get("/api/me/export", headers=athlete).json()["food_logs"] == []
    assert_erased(client.post("/api/food-logs", headers=athlete, json=old))
