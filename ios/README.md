# Talos for iOS

The native iPhone and iPad port targets iOS 17 and later. Its parity baseline includes both the Android stage application at `24c90dd` and the public beta 49 release. The [parity checklist](PARITY.md) records the workflows and evidence needed before release.

## Fast checks

Run these commands from `ios/`.

```sh
./check.sh --static              # Swift type names, localizations, XCTestCase name and dynamic localization guards, fixture discovery and shell syntax
./check.sh --static --fix        # Repair missing TalosCore imports and string terminators
./check.sh                       # Add Swift syntax, route type checking and package tests
./test-simulator.sh --compile    # On a Mac, compile the app and both XCTest targets
./test-simulator.sh --test-built # Run the existing simulator build
```

GitHub Actions runs the fast checks on Linux before allocating a Mac. The Mac compiles all app and test code before starting the club fixture or running UI tests. It reuses the Kotlin framework when its inputs and Xcode version match. Failed builds and simulator runs, including simulator step timeouts, upload any available Xcode result bundles and fixture logs.

Run `./check.sh --fix` for the same repairs followed by Swift validation. Review the resulting diff before committing. Duplicate or missing translations and format argument mismatches still produce file-level diagnostics for review. `--fix` repairs only missing string-table terminators and missing `import TalosCore` lines. Preflight also reports `String.LocalizationValue("prefix.\(value.rawValue)")`, which Apple reads as a format string and shows as a raw key. Those calls are not repaired automatically. Build the exact key in a `let` and pass that value to `String.LocalizationValue`. Preflight also reports duplicate unconditional, module-visible top-level Swift types within a module and app or test types that shadow public `TalosCore` types. CI checks sources without editing them.

A manual workflow run can stop after `preflight` or `compile`. Pushes and pull requests run the full workflow. For an Apple SDK compile check from Linux, use `gh workflow run ios.yml --ref ios/port -f stage=compile`.

For an unsigned iPhone Release build after Linux preflight, use `gh workflow run ios.yml --ref ios/port -f stage=device`. This stage skips simulator setup, XCTest compilation, and test fixtures on the Mac.

Full runs allow 90 minutes for the Mac job and 65 minutes for simulator tests. The 34 serialized UI journeys outlasted the previous 55-minute job limit in run `48442470588`. The separate simulator limit leaves time for setup and for the unsigned release build or failure diagnostics. Compile-only and focused runs keep the 55-minute job limit, and focused simulator tests have a 25-minute limit.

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

The script selects an available iPhone on the newest installed iOS runtime. Set `SIMULATOR_UDID` to target a specific iPhone. The same script runs in GitHub Actions on Apple Silicon. Google’s MediaPipe binary provides arm64 device and arm64 simulator slices. Use a native Apple Silicon shell for simulator testing. On either Mac architecture, run `./test-simulator.sh --device` for an unsigned Release build against the iPhone SDK. This command prepares the movement framework and builds the app without an attached iPhone or simulator. A physical install requires signing, as described below.

### Unsigned iPhone build

Run `gh workflow run ios.yml --ref ios/beta-artifact -f stage=device` after the Linux preflight passes. The Mac job builds a Release app with code signing disabled and uploads the `Talos-unsigned-ipa` artifact. The artifact contains `Talos-unsigned.ipa` and `Talos-unsigned.ipa.sha256`. From the directory that holds both files, run `shasum -a 256 -c Talos-unsigned.ipa.sha256` before you install the IPA.

An unsigned IPA cannot be installed on a stock iPhone. For a direct sideload, sign the app and the widget with a development or ad hoc certificate from an Apple developer team. Each bundle ID needs a provisioning profile that lists the tester's device UDID. The team must enable the HealthKit capability for the app's bundle ID and the App Group `group.cloud.stormlabs.talos.ios` for both bundle IDs. The [HealthKit setup guide](https://developer.apple.com/documentation/healthkit/setting-up-healthkit) and the [App Groups guide](https://developer.apple.com/documentation/xcode/configuring-app-groups) describe these capabilities.

Choose one distribution path for beta testers.

- **TestFlight.** Upload a build signed for App Store distribution through App Store Connect and invite testers. Its profile does not list device identifiers. Testers install the build with the TestFlight app. See [TestFlight](https://developer.apple.com/testflight/).
- **Registered devices.** A development or ad hoc build installs only on devices whose device identifiers are in its provisioning profile. Add each tester's device to the team before you create the profile. See [Distributing your app to registered devices](https://developer.apple.com/documentation/xcode/distributing-your-app-to-registered-devices).

A free Apple Account creates a Personal Team. A Personal Team can sign a build for a device you own, but its provisioning profiles expire after seven days. The app stops launching when its profile expires, and you must sign and install it again. Compare account types at [Apple Developer Program membership](https://developer.apple.com/support/compare-memberships/). Use TestFlight or a paid team for beta testers who depend on the app for longer than a week.

The default club supports the core authenticated routes and manual starter setup. The optional starter suggestion depends on the club's feature availability check, so it appears only when that check enables it. This section covers the app build only. It does not deploy or change the server.

### Personal Team beta IPA

Run `gh workflow run ios.yml --ref ios/beta-artifact -f stage=device -f personal_team_beta=true` after the Linux preflight passes. The Mac job builds a Release app with the `TALOS_PERSONAL_TEAM_BETA` condition, removes the widget extension from the staged copy, and uploads the `Talos-personal-team-beta-ipa` artifact. The artifact contains `Talos-personal-team.ipa` and `Talos-personal-team.ipa.sha256`. From the directory that holds both files, run `shasum -a 256 -c Talos-personal-team.ipa.sha256` before you install the IPA.

This variant omits the Today widget. HealthKit entry points are hidden, so testers enter health values manually. Testers need iOS 17 or later.

The setup below uses one computer, either a Mac or a Windows PC, and one iPhone:

1. Sign in with an Apple Account. A free account creates the Personal Team, and this build needs no paid membership.
2. Install AltServer on the computer. For Windows, follow [AltStore Classic setup for Windows](https://faq.altstore.io/altstore-classic/how-to-install-altstore-windows). For Mac, follow [AltStore Classic setup for macOS](https://faq.altstore.io/altstore-classic/how-to-install-altstore-macos). Connect the iPhone, trust the computer, and use AltServer to install AltStore on the phone.
3. On the iPhone, open Settings, go to General, then VPN & Device Management, and trust the developer app profile. Do this before you open AltStore.
4. If Developer Mode is off, turn it on under Privacy & Security, restart, and confirm the prompt. See [Enabling Developer Mode on a device](https://developer.apple.com/documentation/xcode/enabling-developer-mode-on-a-device).
5. Open AltStore on the phone, import the IPA with the + button in My Apps, and sign it with your Apple Account.
6. Keep AltServer running on the computer, and keep the phone on the same network, so AltStore can refresh the app. A Personal Team profile expires after seven days. Refresh the app or install it again before that date, or the app stops launching.

After the app installs, join the beta through the one-use live beta signup. Open your assigned invite link in Safari or another browser on the iPhone. The link opens `/beta/join`. Create your Talos login on that page with your assigned invite. Then open the installed app and sign in with that Talos login.

Keep the two sets of credentials separate. The Talos login is the account you create on the beta join page with your assigned invite. The Apple Account only signs the app on your computer and in AltStore. Do not enter Apple Account credentials in Talos, and do not enter the Talos login in AltServer or AltStore.

The app’s pose models are bundled directly from the Android asset files. See the [movement core guide](MovementCore/README.md) for framework and capture details.

## Today widget

`TodayWidget/TodayWidget.swift` is a WidgetKit extension (`cloud.stormlabs.talos.ios.widget`) with small and medium families. The app publishes through `Talos/TodayWidgetBridge.swift` whenever the offline Today cache saves an accepted snapshot and clears it on invalidation (sign-out or account switch). Both sides share `today-widget.json` in the App Group container `group.cloud.stormlabs.talos.ios`. The identifier appears in `TodayWidgetSnapshot.appGroupIdentifier`, `Talos/Talos.entitlements` and `TodayWidget/TodayWidget.entitlements`; keep the three in step. A different bundle prefix needs a new group registered under the same Apple team for both App IDs.

- **Data minimization.** `TodayWidgetSnapshot` keeps only the day, language, save time, a readiness code from a fixed list, the check-in flag, eaten and target kilocalories, and one finding title (120 characters at most). It carries no tokens, account or club identifiers, or finding body text. Views mark the values `privacySensitive()` so they are redacted where the system hides sensitive content.
- **File protection.** The file is written atomically with `completeFileProtectionUntilFirstUserAuthentication`. The widget can read it after the first unlock following a restart, including while the phone is locked, and cannot read it before then. Entries show the empty state until that unlock.
- **Staleness.** The widget discards a snapshot whose day is not today in the device time zone. Each timeline holds the current entry and an empty entry at local midnight, and asks for a reload after 30 minutes or at midnight, whichever is sooner. WidgetKit treats that as a request, not a guarantee. The app also asks for a reload after each publish or clear.
- **Unsigned CI and simulator builds.** The Release build in CI uses `CODE_SIGNING_ALLOWED=NO`, so no entitlements are applied. `containerURL(forSecurityApplicationGroupIdentifier:)` then returns nil, publishing quietly does nothing and the widget stays empty. CI proves the extension compiles, links and embeds. It does not prove the App Group, file protection or widget delivery. Swift package tests cover only the projection, the language and day checks, and midnight rejection.
- **Signed device builds.** Sign both targets with a team that has the App Group (and HealthKit for the app). Enable the group for both App IDs in the developer portal, or let automatic signing create it.

Checks needed on a real iPhone before calling the widget done:

1. Install a signed build, sign in, open Today, add the small and medium widgets, and confirm they show the same readiness, finding, check-in and kilocalorie values as Today in English and Bulgarian.
2. Restart the phone and, before unlocking, confirm the widget shows no data. After the first unlock, confirm it fills in, and that it still reads while the phone is locked again.
3. Cross local midnight and confirm yesterday's values disappear without opening the app. Record the actual refresh delay.
4. Sign out and switch accounts. Confirm the widget empties and never shows the earlier athlete's values.
5. Confirm the medium widget opens `talos://tool/checkin` only while the check-in is open, and the widget body opens `talos://tool/today`, with signed-in and signed-out states.
6. Check redaction on the lock screen or with Show Sensitive Content off, and the widget in Large Text and Bulgarian.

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
