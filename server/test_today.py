"""Today: the scoped aggregate behind the phone's home screen and the athlete's dashboard page (SPEC 10.2)."""

from contextlib import contextmanager
from datetime import date

from server import main, today_api
from server.test_club_v2 import group_id
from server.test_readiness import put_checkin
from server.test_records import jump
from server.test_server import api, auth, template, user_id  # noqa: F401 (fixtures)
from server.test_training_nutrition_api import day, exercise_id, make_athlete

SECTIONS = ["readiness", "checkin", "plan", "training", "nutrition", "weight", "records", "next_session", "unread"]


def today(client, headers, **params):
    response = client.get("/api/me/today", params=params, headers=headers)
    assert response.status_code == 200, response.text
    return response.json()


def test_fresh_athlete_gets_every_section_with_empty_states(api, auth):
    client, _ = api
    athlete, headers = make_athlete(client, auth)
    result = today(client, headers)
    assert result["day"] == day() and result["role"] == "athlete" and all(k in result for k in SECTIONS)
    assert result["readiness"]["status"] == "still_learning" and result["readiness"]["still_learning"]
    assert result["checkin"] == {"done": False, "wellbeing": None, "out_of": 25}
    assert result["training"]["sessions"] == [] and result["training"]["total_load"] == 0
    assert result["training"]["acute_chronic"]["still_learning"]
    assert result["nutrition"]["logs"] == 0 and result["nutrition"]["eaten"]["kcal"] == 0
    assert result["weight"] is None and result["records"] == [] and result["unread"] == 0
    assert result["plan"]["logged"] is False


def test_sections_equal_the_separate_routes(api, auth):
    client, _ = api
    athlete, headers = make_athlete(client, auth)
    put_checkin(client, headers, 0, sleep=4, mood=5)
    assert client.post("/api/training-sessions", headers=headers,
                       json={"day": day(), "kind": "gym", "minutes": 60, "rpe": 7, "client_id": "t1"}).status_code == 201
    assert client.put(f"/api/me/weights/{day()}", json={"kg": 70.5}, headers=headers).status_code in (200, 201)
    food = client.get("/api/foods", params={"q": "ориз"}, headers=headers).json()[0]["id"]
    assert client.post("/api/food-logs", headers=headers,
                       json={"day": day(), "meal": "lunch", "food_id": food, "grams": 150}).status_code == 201
    jump(client, headers, 30)
    jump(client, headers, 42, flight=410)  # a first value is not a record yet; beating it beyond MDC95 is (SPEC 8)
    result = today(client, headers)
    route = client.get(f"/api/athletes/{athlete}/readiness", params={"days": 1, "day": day()}, headers=headers).json()
    assert result["readiness"]["factors"] == route["days"][0]["factors"]
    assert result["readiness"]["status"] == route["days"][0]["status"]
    wellbeing = next(f["value"] for f in route["days"][0]["factors"] if f["key"] == "wellbeing")
    assert result["checkin"] == {"done": True, "wellbeing": wellbeing, "out_of": 25}
    assert [s["load"] for s in result["training"]["sessions"]] == [420] and result["training"]["total_load"] == 420
    assert result["training"]["daily"] == [0, 0, 0, 0, 0, 0, 420]  # the Today tile's 7-day bars (SPEC 10.9)
    assert result["training"]["logged_load"] == 420
    assert "series" in result["weight"] and result["body"] is None and result["form"] is None
    load = client.get(f"/api/athletes/{athlete}/load", params={"days": 7, "day": day()}, headers=headers).json()
    assert result["training"]["acute_chronic"]["ratio"] == load["acute_chronic"]["ratio"]
    assert (result["training"]["acute_load"], result["training"]["chronic_load"]) == (load["acute_load"], load["chronic_load"])
    summary = client.get(f"/api/athletes/{athlete}/nutrition/summary", params={"day": day()}, headers=headers).json()
    assert result["nutrition"]["eaten"]["kcal"] == summary["totals"]["kcal"] > 0 and result["nutrition"]["logs"] == 1
    assert result["nutrition"]["target"] == summary["target"]
    weights = client.get(f"/api/athletes/{athlete}/weights", headers=headers).json()
    assert result["weight"]["kg"] == 70.5 and result["weight"]["day"] == day()
    assert result["weight"]["trend_kg"] == (weights["trend"][-1]["trend_kg"] if weights["trend"] else None)
    assert [(r["measure"], r["value"], r["unit"]) for r in result["records"]][:1] == [("jump_height", 42, "cm")]


def test_training_tile_total_includes_all_sessions_while_the_list_stays_short(api, auth):
    client, path = api
    athlete, headers = make_athlete(client, auth)
    with main.database(path) as db:
        db.executemany("INSERT INTO training_sessions(athlete_id, day, kind, minutes, rpe, source, created_at) "
                       "VALUES (?, ?, 'gym', 10, 4, 'manual', ?)", [(athlete, day(), day())] * 501)
    training = today(client, headers)["training"]
    assert len(training["sessions"]) == today_api.MAX_SESSIONS
    assert training["total_load"] == training["daily"][-1] == 501 * 40


def test_plan_lists_todays_items_bounded_and_marks_a_logged_workout(api, auth):
    client, path = api
    coach = auth("coach")
    athlete, headers = make_athlete(client, auth)
    squat = exercise_id(client, coach)
    weekday = date.fromisoformat(day()).weekday()
    items = [{"weekday": weekday, "exercise_id": squat, "sets": 3, "reps": 5}] * 25 + \
            [{"weekday": (weekday + 1) % 7, "exercise_id": squat, "sets": 1, "reps": 1}]
    body = {"title": "Много", "starts_on": day(), "weeks": 1, "athlete_id": athlete, "items": items}
    assert client.post("/api/plans", json=body, headers=coach).status_code == 201
    plan = today(client, headers)["plan"]
    assert len(plan["items"]) == today_api.MAX_PLAN_ITEMS and plan["more"] == 5 and not plan["logged"]
    assert plan["items"][0] == {"plan_id": plan["items"][0]["plan_id"], "plan": "Много", "exercise": "Клякане със щанга",
                                "sets": 3, "reps": 5, "reps_max": 5, "load_kg": None}
    assert client.post("/api/set-logs", headers=headers, json={
        "exercise_id": squat, "day": day(), "set_no": 1, "reps": 5, "load_kg": 60, "rpe": None}).status_code == 201
    assert today(client, headers)["plan"]["logged"]


def test_a_failing_section_is_null_and_the_rest_still_return(api, auth, monkeypatch, caplog):
    client, _ = api
    _, headers = make_athlete(client, auth)

    def broken(context):
        raise RuntimeError("boom")

    monkeypatch.setitem(today_api.SECTIONS, "nutrition", broken)
    result = today(client, headers)
    assert result["nutrition"] is None and result["checkin"] is not None and result["readiness"] is not None
    assert "Today section failed: nutrition" in caplog.text and "RuntimeError: boom" in caplog.text


def test_effective_day_plan_has_full_prescription_and_matches_today(api, auth):
    client, _ = api
    athlete, headers = make_athlete(client, auth, email="plan@demo.test")
    _, other = make_athlete(client, auth, email="other-plan@demo.test")
    coach = auth("coach")
    squat = exercise_id(client, coach)
    weekday = date.fromisoformat(day()).weekday()
    body = {"title": "Squat plan", "starts_on": day(), "weeks": 1, "athlete_id": athlete,
            "items": [{"weekday": weekday, "exercise_id": squat, "sets": 3, "reps": 5, "load_kg": 62.5}] * 25}
    assert client.post("/api/plans", json=body, headers=coach).status_code == 201
    path = "/api/me/day-plan"
    assert client.get(path, headers=coach).status_code == 403
    assert client.get(path, headers=other).json()["plans"] == []
    assert client.get(path, headers=headers, params={"day": day(-2)}).status_code == 422
    for who, load in ((headers, 60), (other, 90)):
        set_log = {"exercise_id": squat, "day": day(-1), "set_no": 1, "reps": 5, "load_kg": load}
        assert client.post("/api/set-logs", headers=who, json=set_log).status_code == 201
    for mode in ("lighter", "rest"):
        assert client.put(f"/api/me/days/{day()}/adjustment", headers=headers,
                          json={"reason": "tired", "mode": mode}).status_code == 200
        response = client.get(path, headers=headers, params={"day": day(), "include_recent": "true"})
        assert response.status_code == 200, response.text
        effective = response.json()
        assert effective["day"] == day() and effective["mode"] == mode
        preview = today(client, headers)["plan"]
        assert preview["adjusted"] == mode
        if mode == "rest":
            assert effective["plans"] == preview["items"] == effective["recent_sets"] == []
        else:
            items = effective["plans"][0]["items"]
            assert len(items) == 25 and len(preview["items"]) == 20
            assert all(item["exercise_id"] == squat and item["sets"] == 2 and item["load_kg"] == 57.5 for item in items)
            assert preview["items"][0]["load_kg"] == items[0]["load_kg"]
            assert [row["load_kg"] for row in effective["recent_sets"]] == [60]


def test_effective_day_plan_filters_history_scope_and_weekday_in_one_read(api, auth, monkeypatch):
    client, path = api
    athlete, headers = make_athlete(client, auth, email="plan-history@demo.test")
    other_athlete = user_id(path, "athlete5")
    coach = auth("coach")
    group = client.post("/api/groups", json={"name": "Day plan test"}, headers=coach).json()["id"]
    assert client.put(f"/api/groups/{group}/members", json={"athlete_ids": [athlete]}, headers=coach).status_code == 200
    squat = exercise_id(client, coach)
    other_exercise = exercise_id(client, auth("coach2"))
    wanted_day = day()
    weekday = date.fromisoformat(wanted_day).weekday()
    with main.database(path) as db:
        club = db.execute("SELECT club_id FROM exercises WHERE id = ?", (squat,)).fetchone()[0]
        other_club = db.execute("SELECT club_id FROM exercises WHERE id = ?", (other_exercise,)).fetchone()[0]

        def add(title, start=wanted_day, weeks=1, member=None, team=None, exercise=squat,
                club_id=club, days=(weekday,), reps=(5,)):
            plan = db.execute(
                "INSERT INTO plans(club_id, title, starts_on, weeks, athlete_id, group_id) VALUES (?, ?, ?, ?, ?, ?)",
                (club_id, title, start, weeks, member, team)).lastrowid
            db.executemany(
                "INSERT INTO plan_items(plan_id, weekday, exercise_id, sets, reps, reps_max, position) "
                "VALUES (?, ?, ?, 3, ?, ?, ?)",
                [(plan, wd, exercise, count, count, pos) for pos, (wd, count) in enumerate(zip(days, reps))])
            return plan

        for n in range(80):
            add(f"History {n}", start=day(-400 - n), team=group)
        club_plan = add("Club")
        group_plan = add("Group", team=group, days=(weekday, (weekday + 1) % 7, weekday), reps=(8, 12, 6))
        personal_plan = add("Individual", member=athlete)
        longest_plan = add("Last day of year plan", start=day(-363), weeks=52)
        add("Other athlete", member=other_athlete)
        add("Other group", team=group_id(path))
        add("Other club", exercise=other_exercise, club_id=other_club)
        add("Ends today", start=day(-7))
        add("Oldest possible expired plan", start=day(-364), weeks=52)
        add("Begins tomorrow", start=day(1))
        add("Wrong weekday", days=((weekday + 1) % 7,))

    full = client.get("/api/plans", headers=headers).json()
    assert sum(plan["title"].startswith("History ") for plan in full) == 80
    full_by_id = {plan["id"]: plan for plan in full}
    expected_ids = [personal_plan, group_plan, club_plan, longest_plan]
    original_database = main.database
    statements = []

    @contextmanager
    def traced_database(db_path):
        with original_database(db_path) as db:
            db.set_trace_callback(statements.append)
            yield db

    monkeypatch.setattr(main, "database", traced_database)
    response = client.get("/api/me/day-plan", headers=headers, params={"day": wanted_day})
    assert response.status_code == 200, response.text
    active = response.json()["plans"]
    assert [plan["id"] for plan in active] == expected_ids
    assert [i["reps"] for i in active[1]["items"]] == [8, 6]
    assert active == [{**{key: full_by_id[pid][key] for key in ("id", "title", "notes")},
                       "items": [i for i in full_by_id[pid]["items"] if i["weekday"] == weekday]}
                      for pid in expected_ids]
    assert sum("from plans" in sql.lower() or "from plan_items" in sql.lower() for sql in statements) == 1


def test_an_athlete_sees_only_their_own_data(api, auth):
    client, path = api
    _, mine = make_athlete(client, auth, email="one@demo.test")
    _, theirs = make_athlete(client, auth, email="two@demo.test")
    assert client.put(f"/api/me/weights/{day()}", json={"kg": 90}, headers=theirs).status_code in (200, 201)
    put_checkin(client, theirs, 0)
    jump(client, theirs, 50)
    result = today(client, mine)
    assert result["weight"] is None and not result["checkin"]["done"] and result["records"] == []
    # The route has no athlete parameter to point elsewhere; unknown parameters are ignored, not obeyed.
    other = user_id(path, "athlete1")
    assert today(client, mine, athlete_id=other)["weight"] is None


def test_staff_get_only_the_next_session_and_the_day_is_bounded(api, auth):
    client, _ = api
    for account in ("coach", "admin"):
        result = today(client, auth(account))
        assert result["role"] == account
        assert all(result[k] is None for k in SECTIONS if k != "next_session")
    headers = auth("athlete1")
    assert today(client, headers, day=day(-1))["day"] == day(-1)
    for bad in (day(-2), day(2), "2026-13-01", "yesterday"):
        assert client.get("/api/me/today", params={"day": bad}, headers=headers).status_code == 422
    assert client.get("/api/me/today").status_code == 401


def test_figure_counts_sets_per_primary_muscle_and_takes_sex_from_the_tape(api, auth):
    client, _ = api
    coach = auth("coach")
    athlete, headers = make_athlete(client, auth)
    assert today(client, headers)["figure"] == {"sex": None, "sets": {}, "assisting_sets": {}, "exercises": {}}
    squat = exercise_id(client, coach)
    for n in (1, 2):
        assert client.post("/api/set-logs", headers=headers, json={
            "exercise_id": squat, "day": day(), "set_no": n, "reps": 5, "load_kg": 60, "rpe": None}).status_code == 201
    assert client.post("/api/measurements", headers=headers, json={
        "kind": "body", "waist_cm": 72, "hip_cm": 98, "neck_cm": 33, "height_cm": 165, "sex": "female", "client_id": "f1"}).status_code == 201
    figure = today(client, headers)["figure"]
    primary = client.get("/api/exercises", headers=headers).json()
    exercise = next(e for e in primary if e["id"] == squat)
    muscles = exercise["muscles_primary"]
    assert muscles
    assert figure == {"sex": "female", "sets": {m: 2 for m in muscles},
                      "assisting_sets": {m: 2 for m in exercise["muscles_secondary"] if m not in muscles},
                      "exercises": {m: [{"name": exercise["name"], "name_en": exercise["name_en"]}]
                                    for m in muscles + exercise["muscles_secondary"]}}
