#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"

if [[ $# -gt 1 || ( $# -eq 1 && "$1" != --static ) ]]; then
    echo "Usage: $0 [--static]" >&2
    exit 2
fi

PYTHONDONTWRITEBYTECODE=1 python3 -m unittest discover -s Tests/Preflight
python3 check.py --only-testing "${TALOS_ONLY_TESTING:-}"
for script in check.sh test-simulator.sh test-auth-fixture.sh; do
    bash -n "$script"
done
if [[ "${1:-}" == --static ]]; then
    exit 0
fi
command -v swiftc >/dev/null || { echo "Install Swift 6 or use --static for localization and shell checks." >&2; exit 1; }

# Check syntax in the full app and test sources, including the camera path, before Apple builds.
find Talos AppTests UITests Sources Tests -type f -name '*.swift' -print0 |
    xargs -0 swiftc -frontend -parse -swift-version 5 -D TALOS_CAMERA
swiftc -typecheck Talos/TalosTool.swift
swift test --jobs 1
