# Talos for iOS

The native iPhone and iPad port targets iOS 17 and later. Its parity baseline includes both the Android stage application at `24c90dd` and the public beta 49 release. The [parity checklist](PARITY.md) records the workflows and evidence needed before release.

## Build the app

Install Xcode with an iOS simulator runtime and install XcodeGen. Select the intended Xcode in Settings or point `DEVELOPER_DIR` at its developer directory. From this directory:

```sh
xcodegen generate
xcodebuild -project Talos.xcodeproj -scheme Talos -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO build
```

Open `Talos.xcodeproj`, select an iPhone or iPad simulator, and run the Talos scheme. Sign a device build with an Apple team that can enable HealthKit for the bundle ID in `project.yml` or for its replacement. Device steps are in the [Apple Watch integration draft](APPLE-WATCH.md).

To run the Swift package suite, build Talos, and exercise the offline timer through the app's Training tab on an iPhone simulator:

```sh
./test-simulator.sh
```

The script selects an available iPhone on the newest installed iOS runtime. Set `SIMULATOR_UDID` to target a specific iPhone.

The standalone [movement core](MovementCore/README.md) has its own Kotlin/Native and Xcode constraints. The SwiftUI target does not link that framework yet.

## Stormnode2 build environment

The Dockur VM on stormnode2 uses Tahoe because the current Kotlin/Native movement framework build is pinned to Kotlin 2.4.21 and its documented Xcode 26.4 baseline. Xcode 26.4 requires macOS Tahoe 26.2 or later. A Sequoia 15.6 or later VM with Xcode 26.3 can build the SwiftUI target and satisfies the iOS 26 SDK upload requirement. Xcode 16.2 on Sonoma 14.5 or later is available for iOS 18.2 development.

The host runs the VM as a dedicated rootless Podman service. Reach the installation console over an SSH tunnel:

```sh
ssh -N -L 18006:127.0.0.1:18006 root@BUILD_HOST
```

Open `http://127.0.0.1:18006` on the device running the tunnel. Persistent storage is under `/vault/talos-macos/guest` on stormnode2. The 96 GB disk image grows as data is written. A systemd timer checks free space and stops the VM if the host drops below 12 GiB available. macOS, Xcode, and simulator runtime storage must fit inside the available physical capacity.

The Swift package can be checked on Linux with `swift test --jobs 1`. Run build and simulator workloads on stormnode2 or an authorized Apple runner. Linux tests exercise Swift models and calculations. They cannot exercise SwiftUI, the signed HealthKit capability or real Apple Watch data.

- [Dockur](https://github.com/dockur/macos)
- [Apple Xcode compatibility](https://developer.apple.com/support/xcode/)
- [Kotlin Multiplatform compatibility](https://kotlinlang.org/docs/multiplatform/multiplatform-compatibility-guide.html)
