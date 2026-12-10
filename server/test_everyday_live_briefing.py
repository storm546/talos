"""Opt-in synthetic end-to-end checks for the configured OpenAI-compatible briefing provider."""
import os
from datetime import date, timedelta

import pytest

from server import insights


@pytest.mark.skipif(os.environ.get("TALOS_BACKTEST_LIVE_MODEL") != "1", reason="requires a configured model")
@pytest.mark.parametrize("language,mode,choices", [
    ("en", None, [("sleep", "Your last three sleep ratings were similar."),
                  ("week", "You logged two walks this week.")]),
    ("bg", "rest", [("readiness", "Днес избра почивка."), ("week", "Тази седмица записа две разходки.")]),
    ("en", None, [("readiness", "You recorded energy on two days."),
                  ("sleep", "There are no sleep ratings to compare.")]),
])
def test_model_ranks_only_verifiable_daily_observations(language, mode, choices):
    facts = {"chosen_mode": mode, "findings": [
        {"card": card, "title": card, "tone": "info", "text": text} for card, text in choices
    ]}
    result = insights.selected_briefing(facts, language, local_only=False)
    assert result is not None, "Provider returned no valid selection"
    text, source = result
    sentences = [sentence for _, sentence in choices]
    allowed = sentences + [" ".join(sentences), " ".join(reversed(sentences))]
    assert text in allowed
    assert source in ("external_model", "local_model")
    if mode == "rest":
        assert text.startswith(sentences[0])


@pytest.mark.skipif(os.environ.get("TALOS_BACKTEST_LIVE_MODEL") != "1", reason="requires configured model")
@pytest.mark.parametrize("language", ["en", "bg"])
def test_synthetic_diary_through_configured_briefing(language):
    today = date(2026, 6, 2)
    diary = {}
    for offset in range(42):
        day = (today - timedelta(days=offset)).isoformat()
        diary[day] = {"sleep": 2 if offset % 2 else 4, "mood": 2 if offset % 2 else 4}
    finding = insights.patterns(insights.Text(language), diary, {}, None, today)
    assert finding is not None
    briefing = insights.selected_briefing({"findings": [finding]}, language, local_only=False)
    assert briefing is not None
    assert briefing[0] == finding["text"]
