#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"

xcodebuild -version
xcodegen generate --spec project.yml
swift test --jobs 1

# Let callers select a device. Otherwise pick an available iPhone from the newest runtime.
if [[ -z "${SIMULATOR_UDID:-}" ]]; then
    SIMULATOR_UDID=$(xcrun simctl list devices available -j | python3 -c '
import json, sys

prefix = "com.apple.CoreSimulator.SimRuntime.iOS-"
devices = json.load(sys.stdin)["devices"]
runtimes = sorted(
    (runtime for runtime in devices if runtime.startswith(prefix)),
    key=lambda runtime: tuple(map(int, runtime[len(prefix):].split("-"))),
    reverse=True,
)
for runtime in runtimes:
    for device in devices[runtime]:
        if device["isAvailable"] and device["deviceTypeIdentifier"].startswith("com.apple.CoreSimulator.SimDeviceType.iPhone-"):
            print(device["udid"])
            sys.exit(0)
sys.exit("No available iPhone simulator. Install an iOS runtime and create an iPhone in Xcode.")
')
fi

xcodebuild -project Talos.xcodeproj -scheme Talos \
    -destination "platform=iOS Simulator,id=$SIMULATOR_UDID" \
    -parallel-testing-enabled NO test
