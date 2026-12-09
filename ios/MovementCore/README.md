# Talos movement core for iOS

The standalone Gradle project compiles the same movement implementation as Android from `core/src/main/kotlin`. It embeds the form catalogue and learned flight weights directly from `core/src/main/resources`. JVM-only batch tools and resource loading are excluded from the iOS build. The Android Gradle project and compiler version are independent of this build.

## Build and test

The [iOS build script](../test-simulator.sh) builds and links this framework into the Talos app. Use JDK 17 and Xcode 26.4 or 26.4.1 with an iOS simulator runtime. To test the movement core independently from the repository root:

```sh
./gradlew --no-daemon :core:test
./gradlew --no-daemon -p ios/MovementCore jvmTest compileKotlinIosArm64
./gradlew --no-daemon -p ios/MovementCore iosSimulatorArm64Test assembleTalosMovementReleaseXCFramework
```

The JVM tests and device arm64 Kotlin library compilation can run on Linux. Simulator tests and framework linking require macOS. The dynamic framework is written to `ios/MovementCore/build/XCFrameworks/release/TalosMovement.xcframework`. It contains device arm64 and simulator arm64 and x86_64 slices. The app embeds one copy of the selected slice. Its hosted XCTest bundle uses that same Kotlin runtime. Run `test-simulator.sh --prepare` from the iOS directory after changing Kotlin sources or assets. Import `TalosMovement` in Swift.

## Capture adapter

Use the Android MediaPipe landmark order and handedness. A `Frame` needs 33 image landmarks (normalised with y down) and 33 world landmarks (hip-centred metres) with per-landmark visibility. Give each frame its increasing presentation timestamp in milliseconds. Pass the oriented frame's width divided by its height as the aspect. For a processed frame with no pose, pass 33 zero-visibility landmarks for each array, as Android does. Keep the original timestamps when frames drop so analysis can refuse uncertain edges.

The Swift interface is generated from the Kotlin Objective-C exports. `MovementAnalysis.shared` provides `jump(frames:test:aspect:view:)`, `reviewJump(frames:test:aspect:view:takeoffMs:landingMs:)`, and `form(frames:exercise:side:aspect:view:)`. Use `jumpJson(analysis:)` and `formJson(metrics:)` for the derived metric contracts. The jump core expects `cmj` or `drop_jump`; readiness uses the CMJ calculation and the separate server upload tag. Manual review must send both selected frame timestamps. For live form use one `FormStream` per set, feed frames in timestamp order, then finalise once for the offline recount and warnings. The jump and form entry points report validation errors to Swift with `throws`. Submit only the derived result via the existing server contract. Videos, pose landmarks and GPS fixes stay on the phone.

The JVM and simulator smoke tests cover framework-source compilation, embedded assets and an analysed synthetic jump. The same test targets replay all 244 reference probability samples from the Android front, side and webcam landmark fixtures, checking timestamps to 1e-8 ms and probabilities to 1e-6. Fixture provenance is recorded in the [Android reference data](../../core/src/test/resources/learned/README.md). They also replay the 300 Android pose frames from a planted squat recording, checking for zero measurable flights and agreement between recorded and streamed squat results. Comparing the complete Apple camera pipeline and movement outputs against Android still requires the reference clips and devices described in [the parity checklist](../PARITY.md).
