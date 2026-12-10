#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"

mode=${1:-test}
if [[ $# -gt 1 ]]; then
    echo "Usage: $0 [--prepare | --compile | --test-built | --movement-tests | --device]" >&2
    exit 2
fi
case "$mode" in
    test|--prepare|--compile|--test-built|--movement-tests|--device) ;;
    *) echo "Unknown iOS build mode: $mode" >&2; exit 2 ;;
esac
if [[ ( "$mode" == test || "$mode" == --test-built ) && "${TALOS_AUTH_FIXTURE:-0}" == 1 && -z "${SIMULATOR_UDID:-}" ]]; then
    echo "Set SIMULATOR_UDID to a dedicated disposable iPhone simulator for the authentication fixture." >&2
    exit 2
fi
if [[ "$(uname -s)" != Darwin ]]; then
    echo "Talos iOS builds require macOS, Xcode 26.4, and JDK 17." >&2
    exit 1
fi

if [[ "$mode" != --prepare && "$mode" != --device && "$(uname -m)" != arm64 ]]; then
    echo "Talos simulator tests need a native Apple Silicon shell for MediaPipe. Use --device for an unsigned iPhone build or run the Apple Silicon workflow." >&2
    exit 1
fi

movement() (
    if [[ -z "${JAVA_HOME:-}" ]]; then
        JAVA_HOME=$(/usr/libexec/java_home -v 17) || { echo "Install JDK 17 to build TalosMovement." >&2; exit 1; }
        export JAVA_HOME
    fi
    # Xcode sets SDKROOT for the app destination. Kotlin/Native selects its own SDK slice.
    unset SDKROOT
    ../gradlew --no-daemon --max-workers=2 -p MovementCore "$@"
)

if [[ "$mode" == --movement-tests ]]; then
    movement iosSimulatorArm64Test
    exit
fi

build_dir="$PWD/build"
if [[ "$mode" == --test-built ]] && ! compgen -G "$build_dir/DerivedData/Build/Products/*.xctestrun" >/dev/null; then
    echo "No compiled Talos tests. Run $0 --compile first." >&2
    exit 2
fi
xcode=(xcodebuild -project Talos.xcodeproj -scheme Talos
       -derivedDataPath "$build_dir/DerivedData"
       -clonedSourcePackagesDirPath "$build_dir/SourcePackages")

if [[ "$mode" != --test-built ]]; then
    ./check.sh --static
    if [[ "${TALOS_REUSE_MOVEMENT:-0}" != 1 || ! -f MovementCore/build/XCFrameworks/release/TalosMovement.xcframework/Info.plist ]]; then
        movement assembleTalosMovementReleaseXCFramework
    fi
    if [[ -n "${GITHUB_OUTPUT:-}" ]]; then
        echo 'movement-ready=1' >> "$GITHUB_OUTPUT"
    fi
    xcodegen generate --spec project.yml
fi

package_device_ipa() {
    local products=$1 out_dir=$2 ipa_name=$3 personal_team=$4
    local app="$products/Talos.app" bundle_id platform executable framework staging
    [[ -d "$app" ]] || { echo "Missing Release device app: $app" >&2; exit 1; }
    bundle_id=$(plutil -extract CFBundleIdentifier raw -o - "$app/Info.plist")
    [[ "$bundle_id" == cloud.stormlabs.talos.ios ]] || { echo "Unexpected bundle ID in $app: $bundle_id" >&2; exit 1; }
    platform=$(plutil -extract DTPlatformName raw -o - "$app/Info.plist")
    [[ "$platform" == iphoneos ]] || { echo "Expected an iphoneos build in $app, found: $platform" >&2; exit 1; }
    executable=$(plutil -extract CFBundleExecutable raw -o - "$app/Info.plist")
    [[ -f "$app/$executable" ]] || { echo "Missing app executable: $app/$executable" >&2; exit 1; }
    [[ -d "$app/PlugIns/TodayWidget.appex" ]] || { echo "Missing embedded widget: $app/PlugIns/TodayWidget.appex" >&2; exit 1; }
    for framework in TalosMovement MediaPipeTasksVision; do
        [[ -f "$app/Frameworks/$framework.framework/$framework" ]] || {
            echo "Missing embedded $framework executable in $app/Frameworks" >&2
            exit 1
        }
    done
    staging=$(mktemp -d)
    mkdir "$staging/Payload"
    ditto "$app" "$staging/Payload/Talos.app"
    if [[ "$personal_team" == 1 ]]; then
        # Personal Team profiles cannot provision the widget extension; strip it from the staged copy only.
        rm -rf "$staging/Payload/Talos.app/PlugIns/TodayWidget.appex"
        [[ -f "$staging/Payload/Talos.app/$executable" ]] || { echo "Missing app executable after widget removal" >&2; exit 1; }
        [[ ! -e "$staging/Payload/Talos.app/PlugIns/TodayWidget.appex" ]] || { echo "Widget still staged for Personal Team variant" >&2; exit 1; }
    fi
    mkdir -p "$out_dir"
    ditto -c -k --sequesterRsrc --keepParent "$staging/Payload" "$out_dir/$ipa_name"
    rm -rf "$staging"
    unzip -tq "$out_dir/$ipa_name"
    (cd "$out_dir" && shasum -a 256 "$ipa_name" > "$ipa_name.sha256")
}

case "$mode" in
    --prepare) exit ;;
    --device)
        # Command-line settings override target settings, so keep the target's TALOS_CAMERA condition explicitly.
        device_settings=()
        personal_team=0
        if [[ "${TALOS_PERSONAL_TEAM_BETA:-0}" == 1 ]]; then
            personal_team=1
            device_settings=(
                'SWIFT_ACTIVE_COMPILATION_CONDITIONS=$(inherited) TALOS_CAMERA TALOS_PERSONAL_TEAM_BETA'
                'CODE_SIGN_ENTITLEMENTS='
            )
        fi
        "${xcode[@]}" -configuration Release -destination 'generic/platform=iOS' CODE_SIGNING_ALLOWED=NO \
            ${device_settings[@]+"${device_settings[@]}"} build
        if [[ -n "${TALOS_DEVICE_ARTIFACT_DIR:-}" ]]; then
            ipa_name=Talos-unsigned.ipa
            [[ "$personal_team" == 1 ]] && ipa_name=Talos-personal-team.ipa
            package_device_ipa "$build_dir/DerivedData/Build/Products/Release-iphoneos" \
                "$TALOS_DEVICE_ARTIFACT_DIR" "$ipa_name" "$personal_team"
        fi
        exit
        ;;
esac

if [[ -z "${SIMULATOR_UDID:-}" ]]; then
    SIMULATOR_UDID=$(xcrun simctl list devices available -j | python3 -c '
import json, sys

prefix = "com.apple.CoreSimulator.SimRuntime.iOS-"
devices = json.load(sys.stdin)["devices"]
runtimes = sorted(
    (runtime for runtime in devices if runtime.startswith(prefix)),
    key=lambda runtime: tuple(map(int, runtime[len(prefix):].split("-"))), reverse=True,
)
for runtime in runtimes:
    for device in devices[runtime]:
        if device["isAvailable"] and device["deviceTypeIdentifier"].startswith("com.apple.CoreSimulator.SimDeviceType.iPhone-"):
            print(device["udid"])
            sys.exit(0)
sys.exit("No available iPhone simulator. Install an iOS runtime and create an iPhone in Xcode.")
')
fi
destination=(-destination "platform=iOS Simulator,id=$SIMULATOR_UDID" -parallel-testing-enabled NO)
if [[ -n "${TALOS_ONLY_TESTING:-}" ]]; then
    if [[ "$mode" == --test-built ]]; then
        python3 check.py --only-testing "$TALOS_ONLY_TESTING" --selection-only
    fi
    IFS=, read -r -a selections <<< "$TALOS_ONLY_TESTING"
    for selection in "${selections[@]}"; do
        destination+=("-only-testing:$selection")
    done
fi

if [[ "$mode" == --compile || "$mode" == test ]]; then
    build_result=()
    if [[ -n "${TALOS_BUILD_RESULT:-}" ]]; then
        build_result=(-resultBundlePath "$TALOS_BUILD_RESULT")
    fi
    "${xcode[@]}" "${destination[@]}" ${build_result[@]+"${build_result[@]}"} build-for-testing
fi
if [[ "$mode" == --compile ]]; then
    exit
fi

if [[ "$mode" == test && -z "${TALOS_ONLY_TESTING:-}" ]]; then
    swift test --jobs 1
    movement iosSimulatorArm64Test
fi
if [[ "${TALOS_AUTH_FIXTURE:-0}" != 1 && -z "${TALOS_ONLY_TESTING:-}" ]]; then
    "${xcode[@]}" "${destination[@]}" test-without-building
    exit
fi

if [[ -n "${RUNNER_TEMP:-}" ]]; then
    result_bundle="$RUNNER_TEMP/Talos.xcresult"
else
    results_dir=$(mktemp -d "$build_dir/retry.XXXXXX")
    result_bundle="$results_dir/Talos.xcresult"
fi
test_command=("${xcode[@]}" "${destination[@]}" -resultBundlePath "$result_bundle"
    -test-timeouts-enabled YES -default-test-execution-time-allowance 180 test-without-building)
if [[ "${TALOS_AUTH_FIXTURE:-0}" == 1 ]]; then
    test_command=(./test-auth-fixture.sh "$SIMULATOR_UDID" "${test_command[@]}")
fi

status=0
"${test_command[@]}" || status=$?
if [[ -d "$result_bundle" ]]; then
    xcrun xcresulttool get test-results tests --path "$result_bundle" |
        python3 check.py --authenticated-results --only-testing "${TALOS_ONLY_TESTING:-}" || status=1
elif [[ "$status" == 0 ]]; then
    echo "Missing XCTest results at $result_bundle" >&2
    exit 1
fi
exit "$status"
