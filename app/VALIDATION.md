# Android validation

These results describe the builds tested between 16 and 20 November 2026. Run the checks below against the version being evaluated. See [the published validation](../docs/validacia.md) for detector accuracy and its limits, and [the core validation notes](../core/VALIDATION.md) for detector methods.

## Run the checks

Use JDK 17, Android SDK 35, and an Android device or emulator connected through `adb`. Run these commands from the repository root.

```sh
./gradlew --no-daemon :core:test :app:assembleDebug :app:assembleDebugAndroidTest
adb install -r app/build/outputs/apk/debug/app-debug.apk
adb install -r app/build/outputs/apk/androidTest/debug/app-debug-androidTest.apk
adb shell am instrument -w jumpscan.app.test/jumpscan.app.AppChecks
python3 app/tools/check_resources.py
python3 app/tools/check_mock_api.py
```

The default instrumentation suite checks account and server isolation, queue persistence, retention after network and HTTP failures, repeat delivery, metric-only payloads, and presentation of previews and localized numbers. The mock API check binds a temporary listener to loopback and uses synthetic data. The optional local reference recordings used in some of the historical tests are separate from the public test fixtures.

## 16 November 2026 · Jump analysis and offline delivery

The API 34 emulator exercised sign-in, jump analysis, upload, history and offline delivery against a local test server. The English and Bulgarian interfaces displayed localized numbers and the selected contact frame. The pending queue retained metrics across a failed delivery and removed the item after acknowledgement.

A two-pass speed experiment compared full-frame analysis with a sparse first pass followed by a narrower heavy-model pass. The measured flight time changed on two of three recordings. The third retained the same flight time but changed some pose metrics. The candidate was withdrawn on 17 November.

| Reference clip | Full analysis | Two-pass analysis | Full flight | Two-pass flight |
| --- | ---: | ---: | ---: | ---: |
| 1 | 263.878 s | 159.599 s | 280 ms | 320 ms |
| 2 | 304.049 s | 197.945 s | 360 ms | 320 ms |
| 3 | 150.456 s | 107.445 s | 360 ms | 360 ms |

Decoding accounted for 86–91% of the sparse passes. These are individual emulator runs on a shared machine. Use physical-device tests for phone performance.

## 17 November 2026 · Detector integration and frame editor

The detector integration passed 37 core tests. Fresh full-frame analysis reproduced the earlier exported metrics for all three recordings. The measured contact timestamps were 4027, 5847 and 2918 ms. The corresponding flight times were 280, 360 and 360 ms, with calculated heights of 9.61, 15.89 and 15.89 cm. These are three regression checks against earlier exports. The independent accuracy measurements are in the published validation.

The frame-editor build passed 43 core tests and the Android instrumentation. Debug replay exercised stepping by source timestamp, applying manual marks, retaining those marks across rotation, rejecting equal edges and recovering from missing landing landmarks. A fresh heavy-model run during that editor test failed in the emulator decoder. The replay verifies editor behavior using previously generated landmarks.

## 18 November 2026 · Release and club workflows

The first signed ARM release passed signature and zip-alignment checks. Fresh processing of two reviewed recordings yielded 280 and 360 ms, matching the prior numeric reference results. Both runs reported the newer `uncertain_timing` warning. On the shared API 34 emulator the analysis timers were 268.979 and 311.905 s, including 242.166 and 283.619 s for decoding.

For the club release, the available core report recorded 55 passing tests. Later verification of the form, nutrition, assistant and training build passed 65 core tests and the Android instrumentation. Tests covered localized inputs, offline form submission with retry and deduplication, and an assistant proposal that applied a write only after explicit confirmation. Those feature checks used local fixtures. The public deployment at the time returned HTTP 404 for the new feature endpoints, so those checks did not establish public feature availability.

The signed 1.1.2 APK also passed signature and zip-alignment checks. It contained `arm64-v8a` and `armeabi-v7a` native libraries. The 1.1.2 core suite was rerun and passed 65 tests. These results cover the November builds and their tested paths.

## 19 November 2026 · Live form coaching

The debug build and 68 core tests passed. A desktop CPU comparison ran the same recordings through MediaPipe Pose Landmarker lite, full and heavy. Lite averaged 31.8–35.9 ms per frame with a p95 of 51–56 ms. Full averaged 46.2–47.5 ms and heavy 113–117 ms. On the public Interval Push-ups recording, lite and full found six complete repetitions. Heavy reported five complete and three unclear against a hand count of six. On a squat recording with a hand count of nine, each model reported eight complete and two unclear. This small sample does not establish accuracy across the exercise catalogue.

The API 34 emulator replayed a ten-second squat video through the live path in English and Bulgarian. Both replays delivered about 13.7 callbacks per second at 30 ms p95 submit-to-result latency. They reported four complete and three unclear repetitions. The recording had a hand count of four. Analysis of the same video at the recorded rate reported five complete and one unclear. Core tests separately cover identical-frame parity. The emulator test did not capture spoken cues or verify upload. This comparison provides no evidence for jumping-jack accuracy, GPU performance, or throughput on a physical phone.

## 20 November 2026 · Diagnostics and in-app capture

The diagnostics build passed 68 core tests, with the optional local fixture test skipped. Instrumentation checked the report's 200-run cap, percentile calculation, CSV formatting, frame-rate matching, manual count persistence and reset. The same stock clip returned no flight in the guided jump test and four counted repetitions in the recorded squat test. A separate live replay reported four repetitions at 13.59 fps. An Android share-sheet receiver opened both report attachments in English and Bulgarian, and the CSV bytes matched.

The capture build passed 69 core tests with the local fixtures installed. Three reference clips reproduced flight times of 280, 360 and 360 ms. A second check compared the previous and current import paths at each source rate and compared the current 60 fps import and capture paths on identical input.

| Input and path | Flight | Calculated height | Check |
| --- | ---: | ---: | --- |
| 30 fps import | 325.19 ms | 12.97 cm | Metrics matched the previous import path at 30 fps |
| 60 fps import | 321.18 ms | 12.65 cm | Metrics matched the previous import path at 60 fps |
| 60 fps capture analysis | 321.18 ms | 12.65 cm | Timestamps, poses, marked edges and result matched the 60 fps import |

The capture check used all 142 frames of the 60 fps test clip. It rejected a 30 fps file presented as a 60 fps recording. The emulator camera supported up to 30 fps, allowing a check of the unavailable-rate screen. Test fixtures exercised framing, countdown and result screens.

Physical-camera checks remain open for the Samsung Galaxy A54 in this historical report. They include fixed rates, sustained frame delivery, framing, countdown audio, end-to-end tracking, and post-landing stop. The published error bands were measured at about 33 fps. The import and capture comparison did not recalibrate those bands at 60, 120 or 240 fps. These emulator runs used API 34 and did not verify Android API 26–33 at runtime.
