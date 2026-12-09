# Apple Watch and Apple Health integration

## iPhone draft

An athlete can open Apple Health in the iOS Profile and explicitly review recent HealthKit readings. A paired Apple Watch contributes data through the iPhone's HealthKit store, alongside other authorized sources. The draft asks for read access to resting and regular heart rate, heart rate variability, sleep, body mass, step count and workouts. Talos displays available readings and keeps the preview in memory for the active screen. Reading the preview uses HealthKit on the iPhone. The athlete can then open a separate form to save selected values to the club. A signed device build needs the HealthKit capability and a localized `NSHealthShareUsageDescription`. [HealthKit authorization](https://developer.apple.com/documentation/healthkit/authorizing-access-to-health-data)

From Check-in, Talos requests and reads only resting heart rate, pulse, HRV and sleep. Athletes can copy resting heart rate and sleep times into the check-in form. The preview labels HealthKit’s SDNN separately from the RMSSD used in readiness. Body mass, steps and workouts are available in the Profile review.

Review requires a fresh explicit action after leaving the screen or backgrounding the app. Before requesting access, the screen asks the athlete to proceed only if the Health store belongs to them. The review destination follows the active Talos session. A sign-out or account change discards in-flight results. HealthKit read permission belongs to the installed app and can survive a Talos account change. HealthKit intentionally makes an empty store and denied read access indistinguishable. Copy describes available data and gives Apple Health as the place to manage access.

| Reading | iPhone preview behavior |
| --- | --- |
| Resting heart rate | Latest direct reading in the previous 24 hours, rounded to whole beats per minute. Accept 25–150 bpm. With no direct reading, use the lowest mean from a five-minute window during the main sleep episode with at least three distinct pulse timestamps. Prefer the sleep publisher when it has a usable window and label the estimate. |
| Sleep | Use asleep stages, grouped by source. Merge overlapping segments and gaps of at most 30 minutes from the same source. Choose the longest episode ending today in the phone's local time zone. Show window start and end. The window can include brief waking periods. |
| Heart rate variability | Show the most recent available positive Apple SDNN result from the previous 24 hours, in milliseconds. Talos readiness requires RMSSD. Keep the two measurements distinct in UI, storage and API contracts. |
| Body mass | Show the latest reading from today, rounded to 0.1 kg, within 20–400 kg. |
| Steps | Show HealthKit's cumulative total for the local day when available. Compare the total with Health on a real device with overlapping iPhone and Watch records. |
| Workouts | Show completed workouts from today and yesterday. Round active duration down to a whole minute and accept 1–600 minutes. Check the actual end timestamp so a paused workout cannot be treated as finished early. |

Source and observation time accompany individual measurements. Where HealthKit indicates Watch submission or device metadata, the source label identifies Apple Watch as well as the publishing app. This metadata describes provenance available in HealthKit. It can be absent, and a third-party publisher may contribute its own measurements.

## Review and confirm imports

An athlete can use three review flows. Each club write requires a separate save or confirmation.

- **Check-in.** In Today, open the check-in and review Apple Health. Applying the preview fills available resting pulse and sleep times for the current form day. The athlete can edit them, choose the five wellbeing ratings and optionally enter training minutes and effort together. Save sends the form to `PUT /api/me/checkins/{day}`. The sample source and observation time remain visible until the associated value changes. SDNN stays in the preview.
- **Weigh-in.** In Profile, open Apple Health, review readings, then select **Review weigh-in**. The form shows the publisher, observation time and measured weight. The athlete can edit the date and kilograms. Selecting a different day requires a manual weight. Saving replaces any weigh-in for that day using `PUT /api/me/weights/{day}`. The app checks the athlete, date and weight in the receipt.
- **Training.** In Profile, open **Review workout imports**. Talos checks the athlete’s existing club workouts for start times within five minutes and hides locally handled workouts. Club training entries with only a date and duration cannot be matched by start time. If history is unavailable because of a connection or service issue, the form identifies that limitation. The athlete reviews the activity, date, publisher and active minutes, chooses a training category and RPE, and confirms the import. The app posts the selected day, category, minutes, RPE, manual source and a random client ID to `POST /api/training-sessions`.

Confirmed workout requests are saved on-device before the first send. Reopening **Review workout imports** shows that athlete’s pending requests even without a new HealthKit reading. Retries reuse the original bytes and client ID. A matching receipt or an erased-ID response resolves the request. The athlete can dismiss a new suggestion or discard a pending retry. Discarding a retry cannot undo a write the club already accepted. HealthKit identifiers, raw samples, publisher and workout timestamps stay on-device. Each server and athlete has a separate protected file excluded from backups.

In Profile → Apple Health, an athlete can enable **Show my steps on Today**. That control requests step-count access. Today reads the local day's aggregate when the tab appears, the app returns to the foreground or the athlete pulls to refresh. The count stays in memory and never enters a club payload.

**Suggest my workouts on Today** is a separate preference that requests workout access. Today shows up to three recent workouts the athlete has yet to handle, using the same two-day window and duplicate check as Profile. Athletes can dismiss a suggestion or open the training import confirmation. Both Today preferences are stored in the signed-in session's device-only Keychain record. Signing out clears them. HealthKit read permission can outlive that Talos session. Other Health readings use the explicit review flow.

Durable offline edits for check-in and weight remain open. Both routes replace the value for a day, so a delayed retry needs to account for intervening edits and erasure. See the [parity acceptance inventory](PARITY.md).

## Future Watch workout capture

A watchOS companion can start an athlete-requested workout with `HKWorkoutSession` and `HKLiveWorkoutBuilder`. Link one Watch workout to one Talos draft using an opaque session identifier. Begin and end the workout on the Watch, let the user confirm the session there, and store it in HealthKit through the workout builder. Mirror live status and permitted metrics to the iPhone using the HealthKit workout-session API. The iPhone still asks for category and RPE before a Talos training-log save. Handling reconnection, completion away from the iPhone and duplicate mirrored events requires testing on actual paired hardware. This stage requires its own Watch target, signing, HealthKit read and write purpose strings, workout-processing configuration and user consent. [Building a workout app](https://developer.apple.com/documentation/healthkit/building-a-workout-app-for-apple-watch) · [Workout mirroring](https://developer.apple.com/documentation/healthkit/hkworkoutsession/startmirroringtocompaniondevice())

## Verification before claiming parity

| Test on a real iPhone with a paired Apple Watch | Expected behavior |
| --- | --- |
| Build and install the signed iOS app, then open the Apple Health screen in English and Bulgarian | HealthKit capability and localized purpose copy appear. Screen functions with Dynamic Type, VoiceOver and dark appearance. |
| Allow all types, then allow one type only | Show only the records returned for readable types. The OS read-access screen remains the authority for permissions. |
| Deny all reads, use an empty Health store, and revoke prior access | Show a neutral empty state as appropriate. Revoked or stale readings disappear on a new review. |
| Record a Watch workout while iPhone is out of range, return and sync | Recent workout appears when HealthKit receives it. Show its start, active minutes and actual publisher. |
| Record recent and prior-day weights and cross-midnight sleep with multiple stage records | Only today's weight appears. Adjacent sleep stages form one source-specific window, even across a daylight-saving transition. |
| Enable steps on Today. Compare iPhone-only and overlapping iPhone and Watch totals with Apple Health. Disable, sign out, switch athletes and cross local midnight. | Refresh shows the local-day aggregate. Disabling hides it, a fresh session starts with it off, and steps produce no club payload. |
| Enable workout suggestions with steps disabled. Sync five recent workouts, including a duplicate of an existing club workout, then dismiss or confirm an eligible suggestion. Repeat after confirming offline, crossing midnight, revoking access and switching accounts. | Today shows up to three eligible workouts. Club, pending and dismissed entries are suppressed. HealthKit details stay local during review. A confirmed log can be retried from Profile. Workouts age out after yesterday and a new Talos session starts with suggestions off. |
| Compare a recent resting pulse, a direct-reading gap, and a recent SDNN reading | Source and time appear, fallback shows as an estimate when supported, and SDNN remains distinct from RMSSD. |
| Background or leave during a query, switch accounts and return | Clear prior preview and require a fresh action for the current athlete. |
| For check-ins, accept, edit, cancel and save. Repeat for weigh-in and training, including offline workout retry, discard and erasure | Only confirmed form fields reach the expected API. A repeated workout save creates one session. A stale snapshot cannot reappear under a different owner. |

Swift package tests cover the preview's local date, source selection, bounds and workout rules. The full Apple Health and Watch matrix requires a signed build and physical devices. Record device and OS versions, permission choices, expected and actual readings, and receipt IDs for confirmed saves. Use synthetic or consenting test accounts for any captured evidence.
