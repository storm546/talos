# Android health sources

From Today or Profile, open **Health apps**. Each Talos profile chooses its own source. A device link belongs to one profile at a time, including the local personal profile. Choosing another profile does not expose the first profile’s readings.

## Samsung Health and Mi Fitness

Enable sharing with Health Connect inside Samsung Health or Mi Fitness. In Talos, choose that publisher and review the Android permissions. Talos filters Health Connect requests by the selected app’s package. This covers steps, recent workout summaries and the check-in measurements that the publisher makes available. Partial permission grants and empty records are supported. Selecting **All Health Connect sources** uses the platform’s combined step aggregate. Sources and devices can differ in the measurements they publish.

- [Samsung’s Health Connect integration](https://developer.samsung.com/health/blog/en/accessing-samsung-health-data-through-health-connect)
- [Mi Fitness on Google Play](https://play.google.com/store/apps/details?id=com.xiaomi.wearable)

## Huawei Health

The standard build accepts the motion path detail JSON file extracted from a Huawei Health account export. It previews up to 100 recent activities and keeps the selected import on the phone. Start time and duration are in milliseconds in the export. Talos discards coordinates, detailed samples and identifying fields, and merges repeated imports by start time. A connected user can separately review a saved duration and choose to add it to their activity log. **Clear saved Huawei activities** removes the local imported history.

- [Huawei privacy services](https://consumer.huawei.com/en/privacy/)
- [Motion path detail export format and example](https://github.com/CTHRU/Hitrava#json-file-conversion-example)

## Building the optional Huawei Health Kit connector

The registered build uses Huawei's native Health Kit SDK. Talos asks the signed-in Huawei user for the read-only step scope. When authorized, personal Today and the Huawei preview read the daily step aggregate. Revoking or denying access leaves the export importer available.

1. In the Huawei developer console, register the Android app using its actual application ID and signing certificate SHA-256 fingerprint. Enable Health Kit and obtain access to the step-read scope for the region and distribution being tested.
2. Pass the assigned numeric app ID as the Gradle project property `talosHuaweiAppId`. For example, set it in the build user's private Gradle properties file. Run the normal signed Android build. Only builds supplying this property resolve Huawei’s SDK from its official Maven repository and compile the registered connector. The ID is public app metadata. Never pass an OAuth client secret.
3. On a compatible phone with HMS Core, Huawei Health, and at least one synced step reading, connect Huawei Health from **Health apps**. Confirm that the Huawei consent screen requests steps only. Compare the displayed total to the Huawei app, revoke access in Huawei, then confirm Talos stops receiving readings. A build signed by a different key needs its own registered fingerprint.

Training fixtures test account switches, permission-denied callbacks, and explicit local linking. End-to-end vendor authorization requires an approved application and a consenting user on compatible hardware.

- [Huawei’s Android Health Kit SDK integration and signing requirements](https://github.com/HMS-Core/hms-health-demo-kotlin#installation)
- [Huawei Health Kit](https://developer.huawei.com/consumer/en/hms/huaweihealth/)
