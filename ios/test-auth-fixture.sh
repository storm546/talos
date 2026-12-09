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
    exec python3 - "$fixture" <<'PYTHON'
import socket
import sys
from pathlib import Path

import uvicorn

from server.main import app
from server.seed import seed

fixture = Path(sys.argv[1])
seed()
with socket.socket() as listener:
    listener.bind(("127.0.0.1", 0))
    listener.listen()
    (fixture / "url").write_text(f"https://127.0.0.1:{listener.getsockname()[1]}")
    config = uvicorn.Config(app, host="127.0.0.1", ssl_certfile=str(fixture / "server.pem"),
                            ssl_keyfile=str(fixture / "server.key"), access_log=False)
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
result_bundle="${RUNNER_TEMP:?}/Talos.xcresult"
TEST_RUNNER_TALOS_TEST_SERVER_URL="$server_url" "$@" -resultBundlePath "$result_bundle" test
xcrun xcresulttool get test-results tests --path "$result_bundle" | python3 -c '
import json, sys

required = {
    "testAthleteSignInCheckInHealthAndSignOut",
    "testAthleteQuickFoodPersistsAfterRelaunchAndCanBeDeleted",
    "testAthleteReviewsAndCopiesRecentMeal",
    "testAthleteWorkoutResumesAfterRelaunchAndSavesCompletedSet",
    "testCheckInURLContinuesAfterSignIn",
    "testAthleteWeekRestoresSelectedWeekAfterRelaunch",
    "testAthleteReflectionSavesEditsAndDeletesInWeekHistory",
    "testAthleteSavesManualTapeMeasurementAndRefetchesHistory",
    "testAthleteReplyAppearsInTheirThreadAfterRelaunch",
    "testAthleteRecordsAndTrainingLoadReadFromClub",
    "testAthleteLeaderboardOptInNeedsCoachForMinor",
    "testAthleteOpensActiveClubTestAndSeesCancelledSession",
    "testAthleteLogsManualSessionAndConfirmsRestDay",
    "testAthleteLogsWeightAndRefetchesDiary",
    "testAthleteSavesMaintainGoalAndRefetchesNutritionPlan",
}

def collect_passes(node):
    if isinstance(node, list):
        for child in node:
            collect_passes(child)
    elif isinstance(node, dict):
        if node.get("result") == "Passed":
            required.discard(node.get("name", "").partition("(")[0])
        for child in node.values():
            collect_passes(child)

collect_passes(json.load(sys.stdin))
if required:
    sys.exit("Authenticated simulator tests did not pass or were skipped: " + ", ".join(sorted(required)))
'
