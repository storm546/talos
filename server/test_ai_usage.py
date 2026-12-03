"""Model chain hardening (SPEC 10.6): lenient tool rounds, plain load words, usage records, limits and balance handoff.
Every model and balance answer comes from a fake transport; no test touches the network."""

import json

import httpx
import pytest

from server import assistant_api, food_sources, main
from server.test_assistant import REAL_CLIENT, calls, chat, fake_model, fallback_setup, results  # noqa: F401
from server.test_server import api, auth, template, user_id  # noqa: F401


@pytest.fixture(autouse=True)
def fresh_state(monkeypatch):
    monkeypatch.setattr(assistant_api, "_cooldowns", {})
    monkeypatch.setattr(assistant_api, "_balances", {})
    for name in ("JUMPSCAN_LLM_BALANCE_URL", "JUMPSCAN_LLM_MIN_BALANCE_USD", "JUMPSCAN_ASSISTANT_DAILY_LIMIT",
                 "JUMPSCAN_LLM_FALLBACK", "JUMPSCAN_NANOGPT_KEY_FILE"):
        monkeypatch.delenv(name, raising=False)


def test_six_parallel_tool_calls_run_four_and_ask_again_for_the_rest(api, auth, fake_model):
    client, path = api
    athlete_id = user_id(path, "athlete1")
    six = calls(*[("training_load", {"athlete_id": athlete_id})] * 6)
    observed = fake_model(six, "Готово.")
    response = chat(client, auth("athlete1"), "Какво е натоварването ми?")
    assert response.status_code == 200, response.text
    assert response.json()["reply"] == "Готово."
    replies = [message for message in observed[1][0] if message["role"] == "tool"]
    assistant, = [message for message in observed[1][0] if message.get("tool_calls")]
    assert [reply["tool_call_id"] for reply in replies] == [call["id"] for call in assistant["tool_calls"]]
    contents = [json.loads(reply["content"]) for reply in replies]
    assert all("data" in content for content in contents[:4])
    assert all("again" in content["error"] for content in contents[4:]) and len(contents) == 6


def test_null_content_think_blocks_and_odd_call_ids_are_accepted(api, auth, fake_model):
    client, _ = api
    odd = {"content": None, "tool_calls": [
        {"id": "functions.list_jumps:0", "function": {"name": "list_jumps", "arguments": {}}},
        {"id": "functions.list_jumps:0", "type": "function", "function": {"name": "list_jumps", "arguments": "{}"}},
        {"function": {"name": "list_jumps", "arguments": "{}"}}]}
    observed = fake_model(odd, {"content": "<think>The user wants jumps.</think>\nYour last jump was 40 cm."})
    response = chat(client, auth("athlete4"), "Show my jumps.")
    assert response.status_code == 200, response.text
    assert response.json()["reply"] == "Your last jump was 40 cm."
    ids = [message["tool_call_id"] for message in observed[1][0] if message["role"] == "tool"]
    assert len(ids) == len(set(ids)) == 3 and ids[0] == "functions.list_jumps:0"
    fake_model("Reasoning only</think>Hello.")
    assert chat(client, auth("athlete4"), "Hi").json()["reply"] == "Hello."


def test_last_round_text_is_answered_even_with_tool_calls(api, auth, fake_model):
    client, _ = api
    loop = calls(("list_jumps", {}))
    last = {**calls(("list_jumps", {})), "content": "Here is what I found."}
    fake_model(*([loop] * assistant_api.TOOL_ROUNDS), last)
    response = chat(client, auth("athlete4"), "Show my jumps.")
    assert response.status_code == 200 and response.json()["reply"] == "Here is what I found."


def test_prompt_and_load_results_use_plain_words(api, auth, fake_model):
    client, path = api
    athlete_id = user_id(path, "athlete1")
    observed = fake_model(calls(("training_load", {"athlete_id": athlete_id})), "Done.")
    chat(client, auth("athlete1"), "How is my training load?")
    system = observed[0][0][0]["content"]
    assert "never write RPE, sRPE, ACWR, AU, arbitrary units" in system and "everyday words" in system
    load, = results(observed, 1)
    assert "how hard it felt (0-10) times its minutes" in load["how_to_say_it"]
    assert "RPE" not in assistant_api.SKILLS.replace("rpe field", "")


def test_daily_message_limit_is_a_plain_429(api, auth, fake_model, monkeypatch):
    client, _ = api
    monkeypatch.setenv("JUMPSCAN_ASSISTANT_DAILY_LIMIT", "2")
    fake_model("One.", "Two.", "Three.")
    athlete = auth("athlete4")
    assert [chat(client, athlete).status_code for _ in range(2)] == [200, 200]
    response = chat(client, athlete)
    assert response.status_code == 429 and int(response.headers["Retry-After"]) > 0
    assert "try again tomorrow" in response.json()["detail"] and "утре" in response.json()["detail"]
    assert chat(client, auth("athlete1")).status_code == 200  # per user


def nanogpt_setup(monkeypatch, tmp_path, balance, primary=200):
    """fallback_setup plus a balance endpoint on the primary's host that answers `balance`."""
    seen = fallback_setup(monkeypatch, tmp_path, primary)
    key = tmp_path / "primary.key"
    key.write_text("primary-key\n", encoding="utf-8")
    monkeypatch.setenv("JUMPSCAN_LLM_KEY_FILE", str(key))
    monkeypatch.setenv("JUMPSCAN_LLM_BALANCE_URL", "http://a.test/api/check-balance")
    checks = []
    inner = assistant_api.httpx.Client

    def client(**kwargs):
        base = inner(**kwargs)._transport

        def handle(request):
            if request.url.path == "/api/check-balance":
                checks.append(request.headers.get("x-api-key"))
                return httpx.Response(200, json={"usd_spendable_balance": balance})
            return base.handle_request(request)

        return REAL_CLIENT(transport=httpx.MockTransport(handle), **kwargs)

    monkeypatch.setattr(assistant_api.httpx, "Client", client)
    return seen, checks


def test_low_balance_hands_off_and_is_cached(api, auth, monkeypatch, tmp_path):
    client, _ = api
    seen, checks = nanogpt_setup(monkeypatch, tmp_path, 0.42)
    for _ in range(2):
        assert chat(client, auth("athlete4"), "Hello.").json()["reply"] == "Answer from third."
    assert "a.test" not in [host for host, _, _ in seen]
    assert checks == ["primary-key"]  # cached for 10 minutes, key sent only as x-api-key


def test_enough_balance_keeps_the_primary(api, auth, monkeypatch, tmp_path):
    client, _ = api
    monkeypatch.setenv("JUMPSCAN_LLM_MIN_BALANCE_USD", "2.50")
    seen, checks = nanogpt_setup(monkeypatch, tmp_path, 3.0)
    assert chat(client, auth("athlete4"), "Hello.").json()["reply"] == "Answer from primary."
    assert checks == ["primary-key"] and [host for host, _, _ in seen] == ["a.test"]


@pytest.mark.parametrize("status, body", [(402, {"error": "payment required"}),
                                          (400, {"error": {"message": "Insufficient credit on this account"}})])
def test_no_credit_replies_hand_off(api, auth, monkeypatch, tmp_path, status, body):
    client, _ = api
    seen = fallback_setup(monkeypatch, tmp_path, 200)
    transport = assistant_api.httpx.Client

    def client_factory(**kwargs):
        base = transport(**kwargs)._transport

        def handle(request):
            if request.url.host == "a.test":
                return httpx.Response(status, json=body)
            return base.handle_request(request)

        return REAL_CLIENT(transport=httpx.MockTransport(handle), **kwargs)

    monkeypatch.setattr(assistant_api.httpx, "Client", client_factory)
    response = chat(client, auth("athlete4"), "Hello.")
    assert response.status_code == 200 and response.json()["reply"] == "Answer from third."
    assert seen[-1][0] == "c.test"


def test_usage_is_recorded_per_model_and_shown_to_admins_only(api, auth, monkeypatch, tmp_path):
    client, path = api
    seen, _ = nanogpt_setup(monkeypatch, tmp_path, 7.25)
    transport = assistant_api.httpx.Client

    def with_usage(**kwargs):
        base = transport(**kwargs)._transport

        def handle(request):
            response = base.handle_request(request)
            if request.url.path.endswith("/chat/completions"):
                data = json.loads(response.read())
                data["usage"] = {"prompt_tokens": 120, "completion_tokens": 30}
                return httpx.Response(200, json=data)
            return response

        return REAL_CLIENT(transport=httpx.MockTransport(handle), **kwargs)

    monkeypatch.setattr(assistant_api.httpx, "Client", with_usage)
    for _ in range(2):
        assert chat(client, auth("athlete4"), "Hello.").status_code == 200
    assert client.get("/api/admin/ai-usage", headers=auth("athlete4")).status_code == 403
    assert client.get("/api/admin/ai-usage", headers=auth("coach")).status_code == 403
    report = client.get("/api/admin/ai-usage", headers=auth("admin")).json()
    assert report["usage"] == [{"model": "primary", "calls": 2, "prompt_tokens": 240, "completion_tokens": 60}]
    assert report["active_model"] == "primary" and report["daily_message_limit"] == 100
    assert report["models"][0] == {"model": "primary", "host": "a.test", "balance_usd": 7.25, "available": True,
                                   "reason": None}
    assert "primary-key" not in json.dumps(report)
    with main.database(path) as db:
        assert db.execute("SELECT SUM(calls) FROM llm_usage").fetchone()[0] == 2


def test_meal_text_model_uses_the_shared_call_and_records_usage(api, monkeypatch):
    _, path = api
    reply = {"foods": [{"name": "rice", "grams": 150, "per100g": {"calories": 130, "protein": 2.7, "carbs": 28,
                                                                   "fat": 0.3}}]}

    def handle(request):
        return httpx.Response(200, json={"usage": {"prompt_tokens": 50, "completion_tokens": 20}, "choices": [
            {"message": {"content": "<think>rice</think>" + json.dumps(reply)}}]})

    monkeypatch.setattr(food_sources.httpx, "Client", lambda **kwargs: REAL_CLIENT(
        transport=httpx.MockTransport(handle), **kwargs))
    foods = food_sources.ask_model("http://meal.test/v1/chat/completions", "meal-model", {}, "rice 150 g")
    assert foods[0]["name"] == "rice"
    with main.database(path) as db:
        assert db.execute("SELECT calls, prompt_tokens FROM llm_usage WHERE model = 'meal-model'").fetchone()[:] == (1, 50)
