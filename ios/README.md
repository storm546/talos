# Talos for iOS

The native iPhone and iPad port targets iOS 17 and later. Its parity baseline includes both the Android stage application at `24c90dd` and the public beta 49 release. The [parity checklist](PARITY.md) records the workflows and evidence needed before release.

## Fast checks

Run these commands from `ios/`.

```sh
./check.sh --static              # Localizations, fixture discovery and shell syntax
./check.sh --static --fix        # Repair missing TalosCore imports and string terminators
./check.sh                       # Add Swift syntax, route type checking and package tests
./test-simulator.sh --compile    # On a Mac, compile the app and both XCTest targets
./test-simulator.sh --test-built # Run the existing simulator build
```

GitHub Actions runs the fast checks on Linux before allocating a Mac. The Mac compiles all app and test code before starting the club fixture or running UI tests. It reuses the Kotlin framework when its inputs and Xcode version match. Failed builds and simulator runs attach their Xcode result bundles to the workflow.

Run `./check.sh --fix` for the same repairs followed by Swift validation. Review the resulting diff before committing. Duplicate or missing translations and format argument mismatches still produce file-level diagnostics for review. CI checks sources without editing them.

A manual workflow run can stop after `preflight` or `compile`. Pushes and pull requests run the full workflow. For an Apple SDK compile check from Linux, use `gh workflow run ios.yml --ref ios/port -f stage=compile`.

XCTest failures show the rerun path (`Target/Class/testMethod`) in the workflow summary. To rerun it on a hosted Mac, use `gh workflow run ios.yml --ref ios/port -f only_test=Target/Class/testMethod`. Separate paths with commas to run several tests in one build. Linux validates every path and starts the club fixture if any selected test needs it. For tests that work without the fixture, set `TALOS_ONLY_TESTING` to the same selection with `--test-built` to reuse a local simulator build. The full pull-request check still runs every required journey.

To add an authenticated journey, instantiate `AuthenticatedFixture` inside its XCTest method. Preflight discovers the method and checks its recorded result. To add a route, update the tool enum and its destination. The URL test covers every declared case automatically.

## Build the app

Install JDK 17, Xcode 26.4 or 26.4.1 with an iOS simulator runtime, and XcodeGen. Select that Xcode in Settings or point `DEVELOPER_DIR` at its developer directory. From this directory:

```sh
./test-simulator.sh --prepare
open Talos.xcodeproj
```

Preparation assembles the shared Kotlin movement framework and generates the Xcode project. The Talos target embeds the dynamic framework for the selected iOS device or simulator. The framework is generated locally and excluded from Git. Run `test-simulator.sh --prepare` from the iOS directory after changing Kotlin sources or assets.

Select an iPhone or iPad simulator, then run or test the Talos scheme. Sign a device build with an Apple team that can enable HealthKit for the bundle ID in `project.yml` or for its replacement. Device steps are in the [Apple Watch integration draft](APPLE-WATCH.md).

To run the movement and Swift package suites, build Talos, and exercise the offline timer through the app’s Training tab on an iPhone simulator:

```sh
./test-simulator.sh
```

The script selects an available iPhone on the newest installed iOS runtime. Set `SIMULATOR_UDID` to target a specific iPhone. The same script runs in GitHub Actions on Apple Silicon. Google’s MediaPipe binary provides arm64 device and arm64 simulator slices. Use a native Apple Silicon shell for simulator testing. On either Mac architecture, run `./test-simulator.sh --device` for an unsigned Release build against the iPhone SDK. This command prepares the movement framework and builds the app without an attached iPhone or simulator. A physical install still requires signing.

The app’s pose models are bundled directly from the Android asset files. See the [movement core guide](MovementCore/README.md) for framework and capture details.

## Stormnode2 build environment

The Dockur VM on stormnode2 uses Tahoe because the current Kotlin/Native movement framework build is pinned to Kotlin 2.4.21 and its documented Xcode 26.4 baseline. Xcode 26.4 requires macOS Tahoe 26.2 or later.

The host runs the VM as a dedicated rootless Podman service. Reach the installation console over an SSH tunnel:

```sh
ssh -N -L 18006:127.0.0.1:18006 root@BUILD_HOST
```

Open `http://127.0.0.1:18006` on the device running the tunnel. Persistent storage is under `/vault/talos-macos/guest` on stormnode2. The 96 GB disk image grows as data is written. A systemd timer checks free space and stops the VM if the host drops below 12 GiB available. macOS, Xcode, and simulator runtime storage must fit inside the available physical capacity.

The Swift package can be checked on Linux with `swift test --jobs 1`. Use stormnode2 for Linux checks and iOS device builds when the VM has enough storage. Use an authorized Apple Silicon runner for the full app simulator. Linux tests exercise Swift models and calculations. They cannot exercise SwiftUI, the signed HealthKit capability or real Apple Watch data.

- [Dockur](https://github.com/dockur/macos)
- [Apple Xcode compatibility](https://developer.apple.com/support/xcode/)
- [Kotlin Multiplatform compatibility](https://kotlinlang.org/docs/multiplatform/multiplatform-compatibility-guide.html)
