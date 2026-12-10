#!/bin/bash
set -euo pipefail

# The caller owns a dedicated simulator for this run and deletes it afterward.
if [[ $# -lt 2 ]]; then
    echo "Usage: $0 SIMULATOR_UDID xcodebuild [options...]" >&2
    exit 2
fi
if [[ "${GITHUB_ACTIONS:-}" != true ]]; then
    echo "The TLS fixture is restricted to the workflow-created iPhone simulator." >&2
    exit 2
fi
simulator=$1
shift
repo=$(cd "$(dirname "$0")/.." && pwd)
fixture=$(mktemp -d "${TMPDIR:-/tmp}/talos-ios-auth.XXXXXX")
server_pid=
cleanup() {
    if [[ -n "$server_pid" ]]; then
        kill "$server_pid" 2>/dev/null || true
        wait "$server_pid" 2>/dev/null || true
    fi
    if [[ -n "${RUNNER_TEMP:-}" && -f "$fixture/server.log" ]]; then
        cp "$fixture/server.log" "$RUNNER_TEMP/TalosFixture.log"
    fi
    rm -rf -- "$fixture"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
umask 077

# A fresh CA signs one local IP certificate. Neither private key enters the simulator.
cat >"$fixture/openssl.cnf" <<'CONFIG'
[req]
distinguished_name = request_name
prompt = no

[request_name]
CN = Talos Simulator Fixture

[root]
basicConstraints = critical,CA:true,pathlen:0
keyUsage = critical,keyCertSign,cRLSign
subjectKeyIdentifier = hash

[server]
basicConstraints = critical,CA:false
keyUsage = critical,digitalSignature,keyEncipherment
extendedKeyUsage = serverAuth
subjectAltName = IP:127.0.0.1
CONFIG
openssl req -new -x509 -newkey rsa:2048 -nodes -sha256 -days 1 -config "$fixture/openssl.cnf" \
    -extensions root -keyout "$fixture/ca.key" -out "$fixture/ca.pem" 2>"$fixture/openssl.log"
openssl req -new -newkey rsa:2048 -nodes -sha256 -config "$fixture/openssl.cnf" \
    -subj '/CN=127.0.0.1' -keyout "$fixture/server.key" -out "$fixture/server.csr" 2>>"$fixture/openssl.log"
openssl x509 -req -sha256 -days 1 -in "$fixture/server.csr" -CA "$fixture/ca.pem" -CAkey "$fixture/ca.key" \
    -CAcreateserial -extfile "$fixture/openssl.cnf" -extensions server -out "$fixture/server.pem" 2>>"$fixture/openssl.log"
openssl x509 -in "$fixture/ca.pem" -outform DER -out "$fixture/ca.cer"

(
    cd "$repo"
    export JUMPSCAN_DB="$fixture/talos.db"
    export JUMPSCAN_DEMO_LOCK=1
    export JUMPSCAN_LLM_URL="http://127.0.0.1:1/v1"
    export JUMPSCAN_LLM_MODEL="simulator-fixture"
    exec python3 - "$fixture" <<'PYTHON'
import json
import re
import secrets
import socket
import sys
from datetime import datetime, timedelta, timezone
from pathlib import Path

import uvicorn

from server import assistant_api, starter_conditions
from server.main import app, database, database_path, password_hash
from server.seed import seed

def fixture_model(client, url, model, headers, messages, tools, *, allow_tools, think=True):
    if not allow_tools and messages[0]["content"].startswith("You write a short daily summary"):
        return {"content": "Your check-in gives context for the day. Review the planned work and log what you complete."}
    if messages[-1]["role"] == "tool":
        return {"content": "Review the proposed weigh-in below."}
    message = messages[-1]["content"]
    weight = re.fullmatch(r"Save (\d{2}\.\d) kg today\.", message)
    if allow_tools and weight:
        return {"tool_calls": [{
            "id": "simulator-weigh-in",
            "type": "function",
            "function": {
                "name": "log_weight",
                "arguments": json.dumps({"day": assistant_api.local_today().isoformat(),
                                         "kg": float(weight[1])}),
            },
        }]}
    return {"content": "This fixture can propose a weigh-in."}

def fixture_post_model(client, url, model, headers, payload, limit):
    # Replaces the network call entirely: the real model is never contacted from this fixture.
    if payload["messages"][0]["content"] != starter_conditions.PROMPT:
        raise RuntimeError("The disposable fixture answers only starter condition-match prompts.")
    return {"choices": [{"message": {"role": "assistant",
                                     "content": json.dumps({"matches": ["celiac"]})},
                         "finish_reason": "stop"}]}

assistant_api.call_model = fixture_model
assistant_api.post_model = fixture_post_model
fixture = Path(sys.argv[1])
seed()
# Give an otherwise unassigned athlete a plan every day, including around midnight.
with database(database_path()) as db:
    athlete_id, club_id = db.execute(
        "SELECT id, club_id FROM users WHERE email = ?", ("athlete3@demo.test",)
    ).fetchone()
    exercise_id = db.execute(
        "INSERT INTO exercises(club_id, name, kind) VALUES (?, ?, 'strength')",
        (club_id, "Fixture squat"),
    ).lastrowid
    plan_id = db.execute(
        "INSERT INTO plans(club_id, athlete_id, title, starts_on, weeks) VALUES (?, ?, ?, ?, 52)",
        (club_id, athlete_id, "Fixture strength plan", (datetime.now(timezone.utc).date() - timedelta(days=1)).isoformat()),
    ).lastrowid
    db.executemany(
        "INSERT INTO plan_items(plan_id, exercise_id, weekday, sets, reps, reps_max, load_kg, position) "
        "VALUES (?, ?, ?, 3, 5, 5, 50, 0)",
        ((plan_id, exercise_id, weekday) for weekday in range(7)),
    )
    # Erasure fixture: athlete8 is not in the demo seed. A non-demo email keeps the demo lock from refusing erasure.
    erasure_salt = secrets.token_bytes(16)
    erasure_id = db.execute(
        "INSERT INTO users(club_id, email, name, role, password_salt, password_hash, consent_recorded, consent_by, "
        "consent_at, under_18, leaderboard_opt_in) VALUES (?, ?, ?, 'athlete', ?, ?, 1, ?, ?, 0, 0) RETURNING id",
        (club_id, "athlete8@fixture.invalid", "Erasure Fixture", erasure_salt, password_hash("demo1234", erasure_salt),
         "Fixture consent", datetime.now(timezone.utc).isoformat()),
    ).fetchone()[0]
    db.execute("INSERT INTO weights(athlete_id, day, kg) VALUES (?, ?, ?)",
               (erasure_id, datetime.now(timezone.utc).date().isoformat(), 81.4))
    template_owner, template_club = db.execute(
        "SELECT id, club_id FROM users WHERE email = ?", ("athlete4@demo.test",)
    ).fetchone()
    template_items = []
    for name in ("Fixture template squat", "Fixture template row"):
        exercise = db.execute(
            "INSERT INTO exercises(club_id, name, kind) VALUES (?, ?, 'strength')", (template_club, name)
        ).lastrowid
        template_items.append({"exercise_id": exercise, "sets": 2, "reps": 5,
                               "load_kg": 45, "rest_s": 70, "superset": 1})
    db.execute(
        "INSERT INTO workout_templates(owner_id, title, items) VALUES (?, ?, ?)",
        (template_owner, "Fixture superset template", json.dumps(template_items)),
    )
with socket.socket() as listener:
    listener.bind(("127.0.0.1", 0))
    listener.listen()
    (fixture / "url").write_text(f"https://127.0.0.1:{listener.getsockname()[1]}")
    config = uvicorn.Config(app, host="127.0.0.1", ssl_certfile=str(fixture / "server.pem"),
                            ssl_keyfile=str(fixture / "server.key"))
    uvicorn.Server(config).run(sockets=[listener])
PYTHON
) >"$fixture/server.log" 2>&1 &
server_pid=$!

# A 401 from the real API proves both the server listener and the TLS chain are ready.
server_url=
for ((i = 0; i < 80; i++)); do
    if ! kill -0 "$server_pid" 2>/dev/null; then break; fi
    if [[ -s "$fixture/url" ]]; then
        candidate=$(<"$fixture/url")
        status=$(curl --silent --noproxy '*' --cacert "$fixture/ca.pem" --max-time 1 \
            -o /dev/null -w '%{http_code}' "$candidate/api/me" || true)
        if [[ "$status" == 401 ]]; then
            server_url=$candidate
            break
        fi
    fi
    sleep 0.25
done
if [[ -z "$server_url" ]]; then
    cat "$fixture/server.log" >&2
    echo "Talos fixture did not become ready over loopback TLS." >&2
    exit 1
fi

xcrun simctl bootstatus "$simulator" -b
xcrun simctl keychain "$simulator" add-root-cert "$fixture/ca.cer"

# xcodebuild strips TEST_RUNNER_ and passes the value to XCTest, not to the app.
TEST_RUNNER_TALOS_TEST_SERVER_URL="$server_url" "$@"
