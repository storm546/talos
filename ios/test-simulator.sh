#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"

mode=${1:-test}
if [[ "$mode" == test && "${TALOS_AUTH_FIXTURE:-0}" == 1 && -z "${SIMULATOR_UDID:-}" ]]; then
    echo "Set SIMULATOR_UDID to a dedicated disposable iPhone simulator for the authentication fixture." >&2
    exit 2
fi
if [[ $# -gt 1 || ( "$mode" != test && "$mode" != --prepare && "$mode" != --device ) ]]; then
    echo "Usage: $0 [--prepare | --device]" >&2
    exit 2
fi
if [[ "$(uname -s)" != Darwin ]]; then
    echo "Talos iOS builds require macOS, Xcode 26.4, and JDK 17." >&2
    exit 1
fi

if [[ -z "${JAVA_HOME:-}" ]]; then
    JAVA_HOME=$(/usr/libexec/java_home -v 17) || { echo "Install JDK 17 to build TalosMovement." >&2; exit 1; }
    export JAVA_HOME
fi

gradle_tasks=(assembleTalosMovementReleaseXCFramework)
if [[ "$mode" == test ]]; then
    if [[ "$(uname -m)" != arm64 ]]; then
        echo "Talos simulator tests need a native Apple Silicon shell for MediaPipe. Use --device for an unsigned iPhone build or run the Apple Silicon workflow." >&2
        exit 1
    fi
    xcodebuild -version
    gradle_tasks+=(iosSimulatorArm64Test)
fi
# Xcode sets SDKROOT for the app destination. Kotlin/Native selects its own SDK for each slice.
(
    unset SDKROOT
    ../gradlew --no-daemon --max-workers=2 -p MovementCore "${gradle_tasks[@]}"
)

xcodegen generate --spec project.yml
case "$mode" in
    --prepare) exit 0 ;;
    --device)
        exec xcodebuild -project Talos.xcodeproj -scheme Talos -configuration Release \
            -destination 'generic/platform=iOS' CODE_SIGNING_ALLOWED=NO build
        ;;
esac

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

test_command=(xcodebuild -project Talos.xcodeproj -scheme Talos
              -destination "platform=iOS Simulator,id=$SIMULATOR_UDID" -parallel-testing-enabled NO)
if [[ "${TALOS_AUTH_FIXTURE:-0}" == 1 ]]; then
    ./test-auth-fixture.sh "$SIMULATOR_UDID" "${test_command[@]}"
else
    "${test_command[@]}" test
fi
