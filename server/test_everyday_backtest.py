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
            finding = insights.patterns(insights.Text("en"), visible, {}, None)
            successes += bool(finding)
            if finding:
                assert "mood" in finding["text"] and "cause" in finding["text"]
    if expect:
        assert successes >= 133, successes  # at least 95% of the 140 positive windows
    else:
        assert successes == 0


def test_future_and_expired_checkins_cannot_change_today():
    today = date(2026, 6, 2)
    rows = {(today - timedelta(days=i)).isoformat(): {"mood": 3} for i in range(21)}
    for offset in range(1, 120):
        rows[(today + timedelta(days=offset)).isoformat()] = {"mood": 1}
        rows[(today - timedelta(days=40 + offset)).isoformat()] = {"mood": 5}
    assert insights.mood_shift(insights.Text("en"), rows, today) is None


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
