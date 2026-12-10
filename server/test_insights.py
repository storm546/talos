"""Today findings and the daily briefing (SPEC 10.9)."""

from concurrent.futures import ThreadPoolExecutor
import json
import shutil
from threading import Event
import re
import time

from fastapi.testclient import TestClient

from server import insights, main
from server.seed import seed
from server.test_readiness import mock_phrase_transport, model_reply
from server.test_server import api, auth, template, temporary_directory, user_id  # noqa: F401 (fixtures)
from server.test_training_nutrition_api import day, make_athlete, put_target

CARDS = {"readiness", "sleep", "nutrition", "weight", "training", "week", "records", "body", "form"}


def check(found):
    for f in found:
        assert set(f) == {"card", "tone", "title", "text"} and f["card"] in CARDS and f["tone"] in ("good", "info", "watch")
        assert f["title"] and f["text"] and "None" not in f["text"] and "nan" not in f["text"]


def test_seeded_athletes_get_findings_in_both_languages():
    with temporary_directory() as directory:
        path = directory / "seeded.db"
        seed(path, readiness=True)
        with TestClient(main.create_app(path)) as client:
            token = client.post("/api/auth/login", json={"email": "athlete1@demo.test", "password": "demo1234"}).json()["token"]
            headers = {"Authorization": "Bearer " + token}
            bg = client.get("/api/me/today", headers=headers).json()["findings"]
            en = client.get("/api/me/today", params={"language": "en"}, headers=headers).json()["findings"]
            check(bg), check(en)
            assert [f["card"] for f in bg] == [f["card"] for f in en]
            assert {"readiness", "nutrition", "training"} <= {f["card"] for f in en}, en
            assert any("," in f["text"] for f in bg)  # Bulgarian decimal comma
            assert not any(re.search(r"\d (kcal|kg|g)\b", f["text"]) for f in bg), bg  # Cyrillic units as in the app
            coach = client.post("/api/auth/login", json={"email": "coach@demo.test", "password": "demo1234"}).json()["token"]
            assert client.get("/api/me/today", headers={"Authorization": "Bearer " + coach}).json()["findings"] == []


def test_fresh_athlete_findings_say_what_is_missing(api, auth):
    client, _ = api
    _, headers = make_athlete(client, auth)
    found = client.get("/api/me/today", params={"language": "en"}, headers=headers).json()["findings"]
    check(found)
    assert {"card": "nutrition", "tone": "info", "title": "Nothing logged today",
            "text": "A photo of the plate or a barcode is the quickest way."} in found
    assert any(f["card"] == "readiness" and f["title"] == "Learning your usual values" for f in found)


def test_today_shows_energy_finding_without_a_protein_target(api, auth):
    client, _ = api
    athlete, headers = make_athlete(client, auth)
    assert put_target(client, auth("coach"), athlete, 2400).status_code == 200
    assert client.post("/api/food-logs", headers=headers, json={"day": day(), "meal": "lunch", "label": "Обяд",
                                                               "kcal": 1750}).status_code == 201
    findings = client.get("/api/me/today", headers=headers).json()["findings"]
    assert {"card": "nutrition", "tone": "info", "title": "Дневна енергийна цел", "text": "Остават 650 ккал."} in findings


def test_rules_for_sleep_weight_and_load():
    t = insights.Text("en")
    good = {"status": "good", "factors": [{"key": "resting_hr", "value": 48.0, "state": "better", "baseline": {"mean": 50.0}}]}
    assert insights.recovery(t, good)["text"] == "Better than usual: resting heart rate 48.0 bpm (usual 50.0)."
    assert insights.recovery(t, good, {"reason": "tired", "mode": "lighter"})["title"] == "Lighter today"
    assert insights.recovery(t, good, {"reason": "tired", "mode": "rest"})["title"] == "Rest today"
    mixed = {"status": "normal", "factors": [*good["factors"], {"key": "wellbeing", "value": 10.0, "state": "worse"}]}
    assert insights.recovery(t, mixed)["text"] == "Below your usual: wellbeing 10.0/25."
    short = {"factors": [{"key": "sleep", "sleep": {"hours": 5.9, "need_hours": [7, 9], "midpoint_sd_min": None, "nights": 0}}]}
    assert insights.sleep(t, short)["tone"] == "watch"
    short["factors"][0]["sleep"]["hours"] = 8.0
    assert insights.sleep(t, short)["title"] == "Time in bed"
    trend = [{"day": f"2026-11-{d:02d}", "trend_kg": 80 - 0.05 * d} for d in range(1, 29)]
    goal = {"goal": {"phase": "lose", "rate_kg_week": 0.5}}
    on_track = insights.weight(t, {"trend": trend}, goal)
    assert on_track["tone"] == "good" and "−0.35 kg a week" in on_track["text"] and "−0.50 kg a week" in on_track["text"]
    assert insights.weight(t, {"trend": trend}, {"goal": {"phase": "gain", "rate_kg_week": 0.25}})["tone"] == "watch"
    spike = {"acute_chronic": {"still_learning": False, "band": "well_above"},
             "acute_load": {"load": 3000, "logged_days": 7}, "chronic_load": {"weekly_load": 2000}}
    summary = insights.training(t, spike)
    assert summary["title"] == "Recorded load" and summary["tone"] == "info"
    assert summary["text"] == "Last 7 days: 3,000 (effort × minutes) from 7 logged days. Usual weekly load: 2,000."
    for days in (0, 1):
        spike["acute_load"] = {"load": 0, "logged_days": days}
        spike["chronic_load"]["weekly_load"] = None
        summary = insights.training(t, spike)
        assert summary["title"] == ("Recorded load" if days else "No load entries")


def test_briefing_phrases_only_findings_and_skips_minors_with_an_external_model(api, auth, monkeypatch):
    client, path = api
    sent = []

    def reply(request):
        sent.append(json.loads(request.content))
        return model_reply("[0]")

    uid, headers = make_athlete(client, auth)
    assert client.get("/api/me/briefing", headers=headers).json()["text"] is None  # no model configured
    monkeypatch.setenv("JUMPSCAN_LLM_URL", "http://127.0.0.1:9")
    monkeypatch.setenv("JUMPSCAN_LLM_MODEL", "local")
    mock_phrase_transport(monkeypatch, reply)
    first = client.get("/api/me/briefing", params={"language": "en"}, headers=headers).json()
    second = client.get("/api/me/briefing", params={"language": "en"}, headers=headers).json()
    assert first["text"] == first["findings"][0]["text"] == second["text"] and first["phrased_by"] == "local_model" and len(sent) == 1
    facts = json.loads(sent[0]["messages"][1]["content"])
    assert set(facts) == {"findings"} and facts["findings"] == [
        {k: f[k] for k in ("card", "tone", "title", "text")} for f in first["findings"]]
    assert "zero-based indices" in sent[0]["messages"][0]["content"]
    # New findings (a food log): the previous text comes back at once, marked stale, while a new one is written.
    food = client.get("/api/foods", params={"q": "банан"}, headers=headers).json()
    assert food and client.post("/api/food-logs", headers=headers, json={"day": day(), "meal": "snack", "food_id": food[0]["id"],
                                                                         "grams": 120, "client_id": "f1"}).status_code == 201
    stale = client.get("/api/me/briefing", params={"language": "en"}, headers=headers).json()
    assert stale["text"] == first["text"] and stale["stale"] is True
    for _ in range(50):
        if not client.app.state.briefings.pending:
            break
        time.sleep(0.1)
    assert len(sent) == 2 and client.get("/api/me/briefing", params={"language": "en"}, headers=headers).json()["stale"] is False
    monkeypatch.setenv("JUMPSCAN_LLM_URL", "https://integrate.api.nvidia.com/v1")
    with main.database(path) as db:
        db.execute("UPDATE users SET under_18 = 1 WHERE id = ?", (uid,))
        db.commit()
    minor = client.get("/api/me/briefing", params={"language": "bg"}, headers=headers).json()
    assert minor["text"] is None and minor["findings"] and len(sent) == 2


def test_briefing_after_erasure_cannot_return_the_old_summary(api, auth, monkeypatch):
    client, path = api
    _, headers = make_athlete(client, auth)
    assert client.post("/api/food-logs", headers=headers, json={
        "day": day(), "meal": "lunch", "label": "Lunch", "kcal": 780}).status_code == 201
    monkeypatch.setenv("JUMPSCAN_LLM_URL", "http://127.0.0.1:9")
    monkeypatch.setenv("JUMPSCAN_LLM_MODEL", "local")
    replies = iter(["Old nutrition summary.", "Fresh summary."])
    monkeypatch.setattr(insights, "selected_briefing", lambda *args, **kwargs: (next(replies), "local_model"))
    assert client.get("/api/me/briefing", headers=headers).json()["text"] == "Old nutrition summary."
    # Another server worker can process the erase against the same database.
    with TestClient(main.create_app(path)) as other:
        assert other.delete("/api/me/data", headers=headers).status_code == 204
    result = client.get("/api/me/briefing", headers=headers).json()
    assert (result["text"], result["stale"]) == ("Fresh summary.", False)


def test_separate_apps_keep_their_own_briefings(api, auth, monkeypatch, tmp_path):
    client, path = api
    _, headers = make_athlete(client, auth)
    second_db = tmp_path / "second.db"
    shutil.copyfile(path, second_db)
    monkeypatch.setenv("JUMPSCAN_LLM_URL", "http://127.0.0.1:9")
    monkeypatch.setenv("JUMPSCAN_LLM_MODEL", "local")
    replies = iter(["First club.", "Second club."])
    monkeypatch.setattr(insights, "selected_briefing", lambda *args, **kwargs: (next(replies), "local_model"))
    assert client.get("/api/me/briefing", headers=headers).json()["text"] == "First club."
    with TestClient(main.create_app(second_db)) as other:
        assert other.get("/api/me/briefing", headers=headers).json()["text"] == "Second club."


def test_briefing_in_flight_at_erasure_cannot_restore_previous_text(api, auth, monkeypatch):
    client, _ = api
    _, headers = make_athlete(client, auth)
    monkeypatch.setenv("JUMPSCAN_LLM_URL", "http://127.0.0.1:9")
    monkeypatch.setenv("JUMPSCAN_LLM_MODEL", "local")
    started, release = Event(), Event()

    def phrase(*args, **kwargs):
        if not started.is_set():
            started.set()
            assert release.wait(5)
            return "Before erasure.", "local_model"
        return "After erasure.", "local_model"

    monkeypatch.setattr(insights, "selected_briefing", phrase)
    with ThreadPoolExecutor(max_workers=1) as pool:
        first = pool.submit(client.get, "/api/me/briefing", headers=headers)
        try:
            assert started.wait(5)
            assert client.delete("/api/me/data", headers=headers).status_code == 204
        finally:
            release.set()
        assert first.result().status_code == 409
    assert client.get("/api/me/briefing", headers=headers).json()["text"] == "After erasure."


def test_personal_pattern_needs_enough_days_and_a_gap_above_noise():
    t = insights.Text("bg")
    start = insights.date(2026, 11, 2)  # Four Monday–Friday logging weeks.
    days = [(start + insights.timedelta(weeks=week, days=weekday)).isoformat()
            for week in range(4) for weekday in range(5)]
    today = insights.date.fromisoformat(days[-1])
    checkins = {d: {"sleep": 2 if n % 2 else 4, "mood": 3} for n, d in enumerate(days)}
    linked = {d: 30.0 if n % 2 else 33.0 for n, d in enumerate(days)}
    found = insights.patterns(t, checkins, linked, 1.0, today)
    assert found["title"] == "Вашата закономерност" and "3,0 см по-нисък" in found["text"], found
    noise = {d: 31.0 + (n % 3) * .3 for n, d in enumerate(days)}
    assert insights.patterns(t, checkins, noise, 1.0, today) is None  # no link: nothing is claimed
    few = {d: c for d, c in list(checkins.items())[:6]}
    assert insights.patterns(t, few, linked, 1.0, today) is None  # under 4 days a side


def load_days(prior, count=12):
    """Pairs of a training day (check-in fields from `prior(n)`) and the next day's jump: lower after odd n."""
    start = insights.date(2026, 11, 2)
    checkins, jumps = {}, {}
    for n in range(count):
        week, session = divmod(n, 2)
        # Alternate Monday and Wednesday exposure so each weekday has both kinds of training.
        offsets = (0, 2) if week % 2 == 0 else (2, 0)
        training_day = start + insights.timedelta(weeks=week, days=offsets[session])
        checkins[training_day.isoformat()] = prior(n)
        jumps[(training_day + insights.timedelta(days=1)).isoformat()] = 30.0 if n % 2 else 33.0
    return checkins, jumps, insights.date.fromisoformat(max(jumps))


def test_load_pattern_reports_counts_and_no_cause_in_both_languages():
    checkins, jumps, today = load_days(lambda n: {"training_minutes": 90 if n % 2 else 30, "rpe": 8 if n % 2 else 3})
    en = insights.patterns(insights.Text("en"), checkins, jumps, 1.0, today)
    assert "3.0 cm lower" in en["text"] and "(6 vs 6 days in 6 weeks" in en["text"], en
    assert "does not show cause" in en["text"]
    bg = insights.patterns(insights.Text("bg"), checkins, jumps, 1.0, today)
    assert "(6 срещу 6 дни" in bg["text"] and "не доказва причина" in bg["text"], bg


def test_load_pattern_counts_explicit_zero_minutes_as_rest():
    checkins, jumps, today = load_days(lambda n: {"training_minutes": 90, "rpe": 8} if n % 2 else {"training_minutes": 0})
    found = insights.patterns(insights.Text("en"), checkins, jumps, 1.0, today)
    assert found and "(6 vs 6 days" in found["text"], found


def test_load_pattern_treats_missing_duration_or_rpe_as_unknown():
    for unknown in ({"mood": 3}, {"training_minutes": 30}, {"rpe": 3}):
        checkins, jumps, today = load_days(lambda n: {"training_minutes": 90, "rpe": 8} if n % 2 else dict(unknown))
        assert insights.patterns(insights.Text("en"), checkins, jumps, 1.0, today) is None, unknown


def test_load_pattern_skips_tied_cutoffs():
    # Both tercile cutoffs equal the common load, so hard and easy days cannot be told apart.
    checkins, jumps, today = load_days(lambda n: {"training_minutes": 90 if n < 2 else 60, "rpe": 5})
    assert insights.patterns(insights.Text("en"), checkins, jumps, 1.0, today) is None


def test_mood_shift_compares_this_week_with_the_four_before():
    t, today = insights.Text("en"), insights.date(2026, 11, 28)
    def week(low):
        return {(today - insights.timedelta(days=n)).isoformat(): {"mood": 2 if low and n < 7 else 4} for n in range(28)}
    low = insights.mood_shift(t, week(True), today)
    assert low["tone"] == "watch" and "averages 2.0 of 5, usually 4.0" in low["text"], low
    assert insights.mood_shift(t, week(False), today) is None
