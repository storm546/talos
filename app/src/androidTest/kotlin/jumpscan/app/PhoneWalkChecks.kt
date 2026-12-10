package jumpscan.app

import android.app.Instrumentation
import android.app.NotificationManager
import android.content.Intent
import android.os.SystemClock
import android.view.View
import android.widget.TextView
import android.widget.Button
import java.time.LocalDate

/** Hardware-independent trace plus the real device's available, permission-gated, or unsupported entry. */
internal fun phoneWalkChecks(test: Instrumentation) {
    val context = test.targetContext
    val guest = context.starterStore()
    val account = context.getSharedPreferences("account", 0)
    require(account.getString("token", "").isNullOrEmpty() && PhoneWalkSession.current == null)
    val permissions = context.getSharedPreferences("permissions", 0)
    withTestPreferences(guest, account, permissions) {
        guest.edit().clear().commit()
        val host = test.startActivitySync(Intent(context, MainActivity::class.java)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)) as MainActivity
        fun view(tag: String): View? = host.page.findViewWithTag(tag)
        fun tap(tag: String) {
            val control = checkNotNull(view(tag)) { "Missing $tag" }
            check(control.isShown && control.isEnabled && control.performClick()) { "Could not tap $tag" }
        }
        try {
            test.runOnMainSync {
                host.openTool("cardio")
                tap("phone-walk-open")
                check(PhoneWalkSession.current == null)
                when {
                    !context.phoneStepHardwareAvailable() -> {
                        check(view("phone-walk-unavailable") != null)
                        check(view("phone-walk-start") == null && view("phone-walk-allow") == null)
                    }
                    !context.canCountPhoneSteps() -> {
                        check(view("phone-walk-allow") != null || view("phone-walk-settings") != null)
                        check(view("phone-walk-start") == null)
                    }
                    else -> check(view("phone-walk-start") != null)
                }
                check(!guest.contains(WALK_ACTIVE))
                // Render the permission controls as well on emulators that do not advertise step hardware.
                if (android.os.Build.VERSION.SDK_INT >= 29) {
                    for (denied in listOf(false, true)) {
                        permissions.edit().putBoolean("phone_walk_denied", denied).apply()
                        host.layout(host.getString(R.string.phone_walk_title), "phone_walk")
                        host.phoneWalkPermission(guest)
                        val message = if (denied) R.string.phone_walk_denied else R.string.phone_walk_permission
                        check((view("phone-walk-permission-info") as TextView).text == host.getString(message))
                        check(view("phone-walk-start") == null)
                        check(view("phone-walk-allow") != null || view("phone-walk-settings") != null)
                    }
                    check(PhoneWalkSession.current == null && !guest.contains(WALK_ACTIVE))
                }
                val today = LocalDate.now()
                val walk = PhoneWalkSession(guest, startNanos = 100_000_000L)
                fun reading(time: Long, counter: Float) = walk.steps.sample(time * 1_000_000L, counter, false)
                guest.edit().putString(WALK_ACTIVE, walk.id).apply()
                reading(90, 2f)
                reading(100, 5300f)
                check(walk.steps.count == null) // One baseline cannot measure any steps.
                reading(120, 5306f)
                reading(120, 5308f) // Duplicate timestamp.
                reading(105, 5303f) // Old event delivered late.
                reading(125, Float.NaN)
                reading(130, 1f) // Counter reset between samples.
                reading(140, 3f)
                check(walk.steps.count == 8L && walk.steps.partial)
                val noReadings = PhoneWalkSteps(0)
                noReadings.sample(1, -1f, false)
                noReadings.sample(2, 1.5f, false)
                check(noReadings.count == null)
                val detector = PhoneWalkSteps(10)
                detector.sample(9, 1f, true)
                detector.sample(10, 0f, true)
                detector.sample(11, 1f, true)
                detector.sample(11, 1f, true)
                detector.sample(12, 1f, true)
                check(detector.count == 2L)
                val previous = PhoneWalkSummary("earlier", today.minusDays(1), 90, 12, false)
                guest.edit().putString(WALK_LAST, previous.encode()).apply()
                guest.setEverydayChoice(today, EverydayChoice(EverydayAction.WALK, false))
                walk.finish(endMs = 50100, date = today)
                host.phoneWalkHome()
                check(view("phone-walk-mark") == null)
                check((view("phone-walk-save") as Button).text == host.getString(R.string.phone_walk_replace))
                val summary = PhoneWalkSummary(walk.id, today, 50, 8, true)
                check(PhoneWalkSummary.read(guest, WALK_REVIEW) == summary)
                check(PhoneWalkSummary.read(guest, WALK_LAST) == previous)
                tap("phone-walk-save")
                check(PhoneWalkSummary.read(guest, WALK_LAST) == summary && !guest.contains(WALK_REVIEW))
                check(guest.everydayChoice(today) == EverydayChoice(EverydayAction.WALK, false))

                // A stale button cannot replace another intention selected elsewhere.
                guest.setEverydayChoice(today, EverydayChoice(EverydayAction.MEAL, false))
                tap("phone-walk-mark")
                check(guest.everydayChoice(today) == EverydayChoice(EverydayAction.MEAL, false))
                check(view("phone-walk-mark") == null)
                guest.setEverydayChoice(today, EverydayChoice(EverydayAction.WALK, false))
                host.phoneWalkHome()
                tap("phone-walk-mark")
                check(guest.everydayChoice(today) == EverydayChoice(EverydayAction.WALK, true))

                val empty = PhoneWalkSession(guest, 500)
                guest.edit().putString(WALK_ACTIVE, empty.id).apply()
                empty.finish(endMs = 2000, date = today)
                host.phoneWalkHome()
                check(PhoneWalkSummary.read(guest, WALK_REVIEW)?.steps == null)
                tap("phone-walk-discard")
                check(PhoneWalkSummary.read(guest, WALK_LAST) == summary)

                // A reboot/process kill leaves just an interruption marker, never a later boot's steps.
                guest.edit().putString(WALK_ACTIVE, "old-process").apply()
                host.phoneWalkHome()
                check(view("phone-walk-interrupted") != null && view("phone-walk-last") != null)
                check(view("phone-walk-finish") == null)
                guest.edit().remove(WALK_ACTIVE).apply()
                account.edit().putString("token", "phone-walk-test").putString("server", "http://127.0.0.1:9")
                    .putLong("user_id", 782133L).apply()
                host.phoneWalkHome()
                check(view("phone-walk-last") == null)
                account.edit().remove("token").remove("user_id").apply()
                host.phoneWalkHome()
                check(view("phone-walk-last") != null)
            }
            if (context.canCountPhoneSteps() && context.phoneStepSensor() != null) {
                test.runOnMainSync { tap("phone-walk-start") }
                val manager = context.getSystemService(NotificationManager::class.java)
                val deadline = SystemClock.elapsedRealtime() + 5000
                var stop = manager.activeNotifications.firstOrNull { it.notification.channelId == "phone_walk" }
                while (stop == null && SystemClock.elapsedRealtime() < deadline) {
                    SystemClock.sleep(80)
                    stop = manager.activeNotifications.firstOrNull { it.notification.channelId == "phone_walk" }
                }
                if (manager.areNotificationsEnabled()) {
                    val notification = checkNotNull(stop) { "Missing recording notification" }.notification
                    test.runOnMainSync { host.home() }
                    notification.actions.single().actionIntent.send()
                } else test.runOnMainSync { tap("phone-walk-finish") }
                val finishBy = SystemClock.elapsedRealtime() + 5000
                while (!guest.contains(WALK_REVIEW) && SystemClock.elapsedRealtime() < finishBy) SystemClock.sleep(80)
                test.runOnMainSync {
                    check(PhoneWalkSession.current == null && guest.contains(WALK_REVIEW))
                    host.phoneWalkHome()
                    tap("phone-walk-discard")
                    tap("phone-walk-start")
                    tap("phone-walk-cancel")
                    check(PhoneWalkSession.current == null && !guest.contains(WALK_REVIEW) && !guest.contains(WALK_ACTIVE))
                }
            }
        } finally {
            test.runOnMainSync {
                PhoneWalkSession.cancel(guest)
                host.finish()
            }
        }
    }
}
