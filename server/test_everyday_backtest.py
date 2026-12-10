"""Forward-only replay of synthetic daily observations through the production insight and briefing rules."""
import random
from datetime import date, timedelta

import pytest

from server import insights


def days(scenario, seed):
    rng = random.Random(seed)
    start = date(2026, 3, 1)
    for i in range(84):
        day = start + timedelta(days=i)
        weekend = day.weekday() >= 5
        poor = bool(rng.getrandbits(1))
        if scenario == "weekend only":
            poor = not weekend
        mood = rng.choice((3, 4))
        if scenario in ("association", "weekend only", "selective reporting", "one unusual week"):
            mood = (2 if poor else 4) + rng.choice((0, 0, 1))
        if scenario == "one unusual week" and i < 77:
            mood = 3
        if scenario == "selective reporting" and poor:
            mood = None
        yield day, {"sleep": 2 if poor else 4, "mood": mood}


@pytest.mark.parametrize("scenario,expect", [
    ("association", True), ("weekend only", False), ("selective reporting", False),
    ("one unusual week", False), ("no relationship", False),
])
def test_forward_replay_without_training_or_wearable(scenario, expect):
    # Seven weekly checkpoints for each of twenty independently generated histories.
    successes = 0
    for seed in range(20):
        rows = list(days(scenario, seed))
        for end in range(41, 84, 7):
            visible = {d.isoformat(): sample for d, sample in rows[end - 41:end + 1]}
            finding = insights.patterns(insights.Text("en"), visible, {}, None, rows[end][0])
            successes += bool(finding)
            if finding:
                assert "mood" in finding["text"] and "cause" in finding["text"]
    if expect:
        assert successes >= 133, successes  # at least 95% of the 140 positive windows
    else:
        assert successes == 0


@pytest.mark.parametrize("fixed_schedule", [True, False], ids=["fixed-weekdays", "linked-within-weekday"])
def test_weekday_only_diaries(fixed_schedule, record_property):
    # Both cohorts log on working days only. In the control, sleep varies between weeks on each weekday.
    people = windows = hits = 0
    start = date(2025, 9, 1)
    for person in range(32):
        rng = random.Random(920130 + person)
        high_weekdays = rng.sample(range(5), 2)
        rows = {}
        person_hits = 0
        for offset in range(120):
            day = start + timedelta(days=offset)
            if day.weekday() >= 5:
                continue
            high = day.weekday() in high_weekdays if fixed_schedule else bool(rng.getrandbits(1))
            rows[day.isoformat()] = {"sleep": 4 if high else 2, "mood": (4 if high else 2) + rng.choice((0, 0, 1))}
            if offset >= 41:
                windows += 1
                person_hits += insights.patterns(insights.Text("en"), rows, {}, None, day) is not None
        people += person_hits > 0
        hits += person_hits
    record_property("people_with_finding_out_of_32", people)
    record_property("windows_with_finding", hits)
    record_property("windows_evaluated", windows)
    if fixed_schedule:
        assert (people, hits) == (0, 0)
    else:
        assert people == 32 and hits >= 0.95 * windows, (people, hits, windows)


def test_future_and_expired_checkins_cannot_change_today():
    today = date(2026, 6, 2)
    rows = {(today - timedelta(days=i)).isoformat(): {"mood": 3} for i in range(21)}
    for offset in range(1, 120):
        rows[(today + timedelta(days=offset)).isoformat()] = {"mood": 1}
        rows[(today - timedelta(days=40 + offset)).isoformat()] = {"mood": 5}
    assert insights.mood_shift(insights.Text("en"), rows, today) is None


@pytest.mark.parametrize("first_offset", [-40, -25, -9, 1, -60])
def test_short_burst_even_across_period_boundary_is_not_a_recurring_pattern(first_offset):
    today = date(2026, 6, 2)
    rows = {}
    for i in range(10):
        day = (today + timedelta(days=first_offset + i)).isoformat()
        rows[day] = {"sleep": 2 if i % 2 else 4, "mood": 1 if i % 2 else 5}
    assert insights.patterns(insights.Text("en"), rows, {}, None, today) is None


def varied_diary(scenario, seed, length):
    rng = random.Random(seed)
    start = date(2026, 3, 1)
    sleep, mood = 3, 3
    for offset in range(length):
        day = start + timedelta(days=offset)
        if scenario == "missing days" and rng.random() < 0.5:
            yield day, None
            continue
        if scenario != "persistent" or rng.random() > 0.5:
            sleep = rng.choice((1, 2, 4, 5))
        if scenario != "persistent" or rng.random() > 0.5:
            mood = rng.randint(1, 5)
        if scenario == "linked":
            mood = (2 if sleep <= 2 else 4) + rng.choice((-1, 0, 1))
        yield day, {"sleep": sleep, "mood": mood}


@pytest.mark.parametrize("scenario", ["independent", "missing days", "persistent", "linked"])
def test_widely_varying_sleep_and_mood(scenario, record_property):
    hits = 0
    for seed in range(400):
        diary = list(varied_diary(scenario, 20261211 + seed, 42))
        rows = {day.isoformat(): sample for day, sample in diary if sample}
        hits += insights.patterns(insights.Text("en"), rows, {}, None, diary[-1][0]) is not None
    record_property("histories_with_finding_out_of_400", hits)
    if scenario == "linked":
        assert hits >= 380, hits
    else:
        assert hits <= 20, hits  # At most 5% on each synthetic null, including autocorrelation.


@pytest.mark.parametrize("scenario", ["persistent", "independent", "linked"])
def test_daily_refreshes_across_four_months(scenario, record_property):
    # Measure people who ever see the finding, not the fraction of overlapping days flagged.
    people = 0
    for seed in range(120):
        rows = {}
        for day, sample in varied_diary(scenario, 79100 + seed, 120):
            rows[day.isoformat()] = sample
            if insights.patterns(insights.Text("en"), rows, {}, None, day):
                people += 1
                break
    record_property("people_ever_shown_finding_out_of_120", people)
    if scenario == "linked":
        assert people >= 114, people
    else:
        assert people <= 12, people  # At most 10% over four months of daily opportunities.


@pytest.mark.parametrize("reply,expected", [
    ("[1, 0]", "You chose rest. You logged a walk."), ("[0]", "You logged a walk."),
    ("[12]", None), ("[1, 1]", None), ("[false]", None), ("[0.0]", None),
    ('{"text":"Increase your dose"}', None), ("[0] then run ten miles", None), ("[]", None),
])
def test_model_can_only_display_existing_evidence(monkeypatch, reply, expected):
    def model(prompt, facts, *, local_only):
        assert local_only
        assert set(facts) == {"findings"}
        return reply, "local_model"
    monkeypatch.setattr(insights, "phrase", model)
    facts = {"findings": [{"text": "You logged a walk."}, {"text": "You chose rest."}],
             "plan_today": ["arbitrary user-entered title"]}
    selected = insights.selected_briefing(facts, "en", local_only=True)
    assert (selected[0] if selected else None) == expected

def test_explicit_rest_wins_even_if_model_selects_a_workout(monkeypatch):
    monkeypatch.setattr(insights, "phrase", lambda *a, **k: ("[1]", "external_model"))
    facts = {"chosen_mode": "rest", "findings": [
        {"card": "readiness", "text": "You chose rest today."},
        {"card": "week", "text": "Last week you logged a walk."},
    ]}
    assert insights.selected_briefing(facts, "en", local_only=False)[0].startswith("You chose rest today.")
