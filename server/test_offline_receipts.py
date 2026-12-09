"""Erasing accepted records must prevent a delayed offline POST from recreating them."""

from concurrent.futures import ThreadPoolExecutor
from datetime import date
from threading import Barrier

from server import main, readiness_api, training_nutrition_api
from server.test_form_api import FORM
from server.test_measurements import ROM
from server.test_server import METRICS, api, auth, template, user_id  # noqa: F401 (fixtures)
from server.test_training_nutrition_api import day, exercise_id
from server.test_workouts import workout


def food(client_id):
    return {"day": day(), "meal": "snack", "label": "Fixture", "kcal": 23, "client_id": client_id}


def assert_erased(response):
    assert response.status_code == 409, response.text
    assert response.json()["code"] == "erased_client_id"


def test_replay_after_bulk_erasure_for_every_offline_post(api, auth, monkeypatch):
    client, path = api
    # Deliberately reuse one opaque key: each record family has its own idempotency namespace.
    key = "same-client-id"
    phone = auth("athlete1")
    browser_token = client.post("/api/auth/login", json={"email": "athlete1@demo.test", "password": "demo1234"}).json()["token"]
    browser = {"Authorization": "Bearer " + browser_token}
    requests = {
        "/api/jumps": {**METRICS, "client_id": key},
        "/api/form": {**FORM, "client_id": key},
        "/api/workouts": workout(key),
        "/api/set-logs": {"day": day(), "exercise_id": exercise_id(client, phone), "set_no": 1,
                          "reps": 5, "workout_client_id": key, "client_id": key},
        "/api/training-sessions": {"day": day(), "kind": "gym", "minutes": 10, "rpe": 2, "client_id": key},
        "/api/measurements": {**ROM, "client_id": key},
        "/api/food-logs": food(key),
        "/api/food-logs/copy": {"from_day": day(), "to_day": day(-1), "client_id": key},
    }
    for route, body in requests.items():
        first = client.post(route, json=body, headers=phone)
        assert first.status_code == 201, (route, first.text)
        # A lost acknowledgement can be retried after the 30-day write window.
        with monkeypatch.context() as later:
            later.setattr(readiness_api, "utc_today", lambda: date.fromisoformat(day(31)))
            later.setattr(training_nutrition_api, "utc_today", readiness_api.utc_today)
            retry = client.post(route, json=body, headers=phone)
            if route in ("/api/training-sessions", "/api/workouts", "/api/set-logs", "/api/food-logs", "/api/food-logs/copy"):
                new_key = client.post(route, json={**body, "client_id": "unseen"}, headers=phone)
                assert new_key.status_code == 422, (route, new_key.text)
        assert retry.status_code == 200 and retry.json() == first.json(), (route, retry.text)

    other = auth("athlete2")
    their_entry = client.post("/api/food-logs", json=food(key), headers=other)
    assert their_entry.status_code == 201
    assert client.delete("/api/me/data", headers=browser).status_code == 204
    assert client.delete("/api/me/data", headers=browser).status_code == 204
    for route, body in requests.items():
        assert_erased(client.post(route, json=body, headers=phone))
    assert client.get("/api/me/export", headers=browser).json()["food_logs"] == []
    assert client.post("/api/food-logs", json=food(key), headers=other).json() == their_entry.json()
    assert client.post("/api/food-logs", json=food("new"), headers=phone).status_code == 201
    assert client.post("/api/food-logs/copy", json={**requests["/api/food-logs/copy"], "client_id": "new"},
                       headers=phone).status_code == 201
    with main.database(path) as db:
        erased = db.execute("SELECT digest FROM offline_receipts WHERE athlete_id=? AND erased=1",
                            (user_id(path, "athlete1"),)).fetchall()
        assert len(erased) >= len(requests)
        assert all(isinstance(row[0], bytes) and len(row[0]) == 32 for row in erased)


def test_copy_retry_ignores_ordinary_food_ids_with_the_same_prefix(api, auth):
    client, _ = api
    athlete = auth("athlete1")
    assert client.post("/api/food-logs", json=food("source-food"), headers=athlete).status_code == 201
    unrelated = client.post("/api/food-logs", json=food("copy-id:note"), headers=athlete)
    assert unrelated.status_code == 201
    copy = {"from_day": day(), "to_day": day(-1), "client_id": "copy-id"}
    first = client.post("/api/food-logs/copy", json=copy, headers=athlete)
    assert first.status_code == 201
    assert all(row["day"] == day(-1) for row in first.json())
    retry = client.post("/api/food-logs/copy", json=copy, headers=athlete)
    assert retry.status_code == 200 and retry.json() == first.json()


def test_batch_rollback_and_unaccepted_keys_remain_usable(api, auth):
    client, _ = api
    athlete = auth("athlete1")
    failed = {"from_day": day(-25), "to_day": day(-1), "client_id": "empty-copy"}
    assert client.post("/api/food-logs/copy", headers=athlete, json=failed).json()["code"] == "nothing_to_copy"
    assert client.post("/api/food-logs/batch", headers=athlete, json={"entries": [food("old")]}).status_code == 201
    assert client.delete("/api/me/data", headers=athlete).status_code == 204
    assert_erased(client.post("/api/food-logs/batch", headers=athlete, json={"entries": [food("fresh"), food("old")]}))
    assert client.get("/api/me/export", headers=athlete).json()["food_logs"] == []
    # Erase again: the rolled-back batch and the failed copy never acquired receipts.
    assert client.delete("/api/me/data", headers=athlete).status_code == 204
    assert client.post("/api/food-logs", headers=athlete, json=food("fresh")).status_code == 201
    assert client.post("/api/food-logs/copy", headers=athlete, json={**failed, "from_day": day()}).status_code == 201


def test_receipts_migrate_existing_rows_and_survive_restart(api, auth):
    client, path = api
    athlete = auth("athlete1")
    normal, copied = food("from-before-upgrade"), {"from_day": day(), "to_day": day(-1), "client_id": "legacy-copy"}
    before_upgrade = client.post("/api/food-logs", headers=athlete, json=normal)
    assert before_upgrade.status_code == 201
    assert client.post("/api/food-logs", headers=athlete, json=food("second-source")).status_code == 201
    copies = client.post("/api/food-logs/copy", headers=athlete, json=copied)
    assert copies.status_code == 201 and len(copies.json()) >= 2
    with main.database(path) as db:
        db.execute("DROP TABLE offline_receipts")  # snapshot the pre-migration schema, retaining legacy logs
    main.init_db(path)
    for row in [before_upgrade.json(), *copies.json()]:
        assert client.delete(f"/api/food-logs/{row['id']}", headers=athlete).status_code == 204
    assert client.delete("/api/me/data", headers=athlete).status_code == 204
    main.init_db(path)
    assert_erased(client.post("/api/food-logs", headers=athlete, json=normal))
    assert_erased(client.post("/api/food-logs/copy", headers=athlete, json=copied))
    # The same client ID remains available for a different request family.
    assert client.post("/api/food-logs", headers=athlete, json=food("legacy-copy")).status_code == 201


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
