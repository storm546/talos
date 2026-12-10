"""Opt-in synthetic end-to-end checks for the configured OpenAI-compatible briefing provider."""
import os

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
