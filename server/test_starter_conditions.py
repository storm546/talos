"""Private, one-shot matching of optional starter guide topics."""

import json
import logging
from types import SimpleNamespace

import httpx
import pytest

from server import assistant_api, main, starter_conditions
from server.test_server import api, auth, template, user_id  # noqa: F401 (fixtures)


PATH = starter_conditions.PATH
PRIVATE_TEXT = "Имам целиакия. private-condition-fixture"
BODY = {"text": PRIVATE_TEXT, "consent": True}


@pytest.fixture
def provider(monkeypatch):
    requests, replies = [], []
    monkeypatch.setenv("JUMPSCAN_LLM_URL", "https://primary.example/v1")
    monkeypatch.setenv("JUMPSCAN_LLM_MODEL", "semantic-matcher")
    monkeypatch.delenv("JUMPSCAN_LLM_KEY_FILE", raising=False)
    monkeypatch.setenv("JUMPSCAN_LLM_FALLBACK", "https://second.example/v1|other-model")
    monkeypatch.delenv("JUMPSCAN_LLM_BALANCE_URL", raising=False)

    def serve(request):
        requests.append(request)
        return replies.pop(0)

    def client(**kwargs):
        return httpx.Client(transport=httpx.MockTransport(serve), **kwargs)

    monkeypatch.setattr(starter_conditions, "httpx", SimpleNamespace(
        Client=client, Timeout=httpx.Timeout, HTTPError=httpx.HTTPError, InvalidURL=httpx.InvalidURL))
    return requests, replies


def answer(content, **fields):
    return httpx.Response(200, json={"choices": [{"message": {"content": content, **fields}}]})


def test_matching_sends_only_the_opted_in_text_and_keeps_no_history(api, auth, provider, caplog):
    client, path = api
    requests, replies = provider
    replies.extend([answer('{"matches":["celiac"]}'), answer('{"matches":[]}')])
    headers = auth("athlete1")
    with caplog.at_level(logging.DEBUG):
        result = client.post(PATH, json=BODY, headers=headers)
        assert result.status_code == 200 and result.json() == {"matches": ["celiac"]}
        assert result.headers["cache-control"] == "no-store"
        other = client.post(PATH, json={"text": "No relevant condition.", "consent": True}, headers=headers)
        assert other.status_code == 200 and other.json() == {"matches": []}
    assert [r.url.host for r in requests] == ["primary.example", "primary.example"]
    for request, text in zip(requests, (PRIVATE_TEXT, "No relevant condition.")):
        payload = json.loads(request.content)
        assert payload["messages"] == [{"role": "system", "content": starter_conditions.PROMPT},
                                       {"role": "user", "content": text}]
        assert set(payload) == {"model", "messages", "temperature", "max_tokens", "store"}
        assert payload["store"] is False
    assert PRIVATE_TEXT not in caplog.text
    with main.database(path) as db:
        assert PRIVATE_TEXT not in "\n".join(db.iterdump())
        assert db.execute("SELECT COUNT(*) FROM assistant_turns").fetchone()[0] == 0
        assert db.execute("SELECT COUNT(*) FROM assistant_requests WHERE user_id = ?",
                          (user_id(path, "athlete1"),)).fetchone()[0] == 2


def test_new_catalogue_topics_are_sent_to_the_provider_and_accepted_by_the_route(api, auth, provider):
    client, _ = api
    requests, replies = provider
    topics = {"hypertension": "артериална хипертония", "chronic_kidney_disease": "хронично бъбречно заболяване",
              "asthma": "бронхиална астма", "lactose_intolerance": "непоносимост към лактоза"}
    replies.append(answer(json.dumps({"matches": list(topics)})))
    result = client.post(PATH, json={"text": "Имам " + ", ".join(topics.values()), "consent": True},
                         headers=auth("athlete1"))
    assert result.status_code == 200 and result.json() == {"matches": list(topics)}
    instructions = json.loads(requests[0].content)["messages"][0]["content"].splitlines()
    for topic, synonym in topics.items():
        assert any(line.startswith(topic + ": ") and synonym in line for line in instructions)


def test_matching_gates_the_provider_and_shares_the_assistant_quota(api, auth, provider, monkeypatch):
    client, _ = api
    requests, replies = provider
    assert client.post(PATH, json=BODY).status_code == 401
    assert client.post(PATH, json=BODY, headers=auth("coach")).status_code == 403
    assert client.post(PATH, json={**BODY, "consent": False}, headers=auth("athlete1")).status_code == 403
    assert client.post(PATH, json=BODY, headers=auth("athlete7")).status_code == 403
    assert not requests
    monkeypatch.setenv("JUMPSCAN_LLM_URL", "http://127.0.0.1:9/v1")
    monkeypatch.setattr(assistant_api, "REQUEST_LIMIT", 1)
    replies.append(answer('{"matches":["joint_pain"]}'))
    headers = auth("athlete7")
    ok = client.post(PATH, json={"text": "x" * 299 + " ", "consent": True}, headers=headers)
    assert ok.status_code == 200 and ok.json() == {"matches": ["joint_pain"]}
    limited = client.post(PATH, json=BODY, headers=headers)
    assert limited.status_code == 429 and int(limited.headers["Retry-After"]) > 0
    assert len(requests) == 1


def test_capability_check_reports_adult_athletes_only_without_calling_the_model(api, auth, provider):
    client, path = api
    requests, _ = provider
    assert client.get(PATH).status_code == 401
    assert client.get(PATH, headers=auth("coach")).status_code == 403
    adult = client.get(PATH, headers=auth("athlete1"))
    assert adult.status_code == 200 and adult.json() == {"available": True}
    minor = client.get(PATH, headers=auth("athlete7"))
    assert minor.status_code == 200 and minor.json() == {"available": False}
    assert not requests
    with main.database(path) as db:
        assert db.execute("SELECT COUNT(*) FROM assistant_requests").fetchone()[0] == 0


def test_invalid_input_never_reaches_model_or_echoes_private_fields(api, auth, provider):
    client, _ = api
    requests, _ = provider
    for invalid in ({"text": PRIVATE_TEXT}, {**BODY, "consent": "true"}, {**BODY, "consent": 1},
                    {**BODY, "text": " "}, {**BODY, "text": " " * 300 + "x"}, {**BODY, PRIVATE_TEXT: 1}):
        response = client.post(PATH, json=invalid, headers=auth("athlete1"))
        assert response.status_code == 422 and PRIVATE_TEXT not in response.text
    assert not requests


def test_invalid_model_output_and_failure_never_go_to_a_fallback(api, auth, provider):
    client, _ = api
    requests, replies = provider
    replies.extend([
        answer('{"matches":["unknown","celiac"]}'), answer('{"matches":["diabetes","diabetes"]}'),
        answer('{"matches": [], "advice": "private text"}'), answer('{"matches":[],"matches":["celiac"]}'),
        answer('{"matches": ["celiac"]} trailing commentary'), answer('{"matches":"celiac"}'),
        answer('{"matches":[]}', tool_calls=[{"id": "unrequested"}]),
        answer('{"matches":["celiac"]}', role="user"),
        httpx.Response(200, json={"choices": [{"message": {"content": '{"matches":["celiac"]}'}}] * 2}),
        httpx.Response(503, text=PRIVATE_TEXT),
        httpx.Response(307, headers={"Location": "https://second.example/v1/chat/completions"}),
    ])
    count = len(replies)
    for _ in range(count):
        result = client.post(PATH, json=BODY, headers=auth("athlete1"))
        assert result.status_code == 503
        assert result.json() == {"detail": assistant_api.model_unavailable().detail}
    assert len(requests) == count and all(request.url.host == "primary.example" for request in requests)
