package jumpscan.app

import android.accessibilityservice.AccessibilityServiceInfo
import android.app.Instrumentation
import android.app.NotificationManager
import android.app.UiAutomation
import android.content.Intent
import android.graphics.Rect
import android.os.Build
import android.os.SystemClock
import android.view.View
import android.view.accessibility.AccessibilityEvent
import android.view.accessibility.AccessibilityManager
import android.view.accessibility.AccessibilityNodeInfo
import java.time.OffsetDateTime
import java.util.UUID

/** Exercise native focus and set actions with the TalkBack service still enabled. */
internal fun talkBackWorkoutChecks(test: Instrumentation) {
    val context = test.targetContext
    val manager = context.getSystemService(AccessibilityManager::class.java)
    check(manager.getEnabledAccessibilityServiceList(AccessibilityServiceInfo.FEEDBACK_SPOKEN)
        .any { it.id.contains("TalkBackService", ignoreCase = true) }) { "Enable TalkBack on the dedicated test device" }
    val automation = test.getUiAutomation(UiAutomation.FLAG_DONT_SUPPRESS_ACCESSIBILITY_SERVICES)
    val notifications = context.getSystemService(NotificationManager::class.java)
    val notificationsEnabled = notifications.areNotificationsEnabled()
    val owner = context.getSharedPreferences("account", 0)
    withTestPreferences(owner, context.getSharedPreferences("workout", 0)) {
        owner.edit().clear().putString("server", "http://127.0.0.1:9").putString("token", "talkback-fixture")
            .putLong("user_id", 782L).commit()
        val host = test.startActivitySync(Intent(context, MainActivity::class.java)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)) as MainActivity
        val draft = WorkoutDraft(UUID.randomUUID().toString(), OffsetDateTime.now().withNano(0).toString(),
            todayLocal(), "TalkBack fixture", null, null, "", mutableListOf(
                LiftExercise(1, "Fixture row", 60, null, null, MutableList(3) { LiftSet("10", "8") })))
        fun findControl(label: String) = automation.rootInActiveWindow?.findAccessibilityNodeInfosByText(label)?.firstOrNull {
            it.isVisibleToUser && it.isClickable &&
                (it.contentDescription?.toString()?.equals(label, ignoreCase = true) == true ||
                    it.text?.toString()?.equals(label, ignoreCase = true) == true)
        }
        fun node(label: String): AccessibilityNodeInfo {
            val deadline = SystemClock.uptimeMillis() + 5000
            do {
                findControl(label)?.let { return it }
                SystemClock.sleep(80)
            } while (SystemClock.uptimeMillis() < deadline)
            error("Accessible workout action was unavailable: $label")
        }
        val logNextLabel = host.getString(R.string.workout_log_next)
        fun setTitle(set: Int) = host.getString(R.string.workout_next_set, "Fixture row", set, 3)
        try {
            test.runOnMainSync { WorkoutDraft.save(host, draft); host.workoutActive() }
            automation.waitForIdle(250, 5000)
            val first = node(logNextLabel)
            check(first.className.toString() == "android.widget.Button")
            if (!first.isAccessibilityFocused) {
                val event = automation.executeAndWaitForEvent(
                    { check(first.performAction(AccessibilityNodeInfo.ACTION_ACCESSIBILITY_FOCUS)) },
                    { it.eventType == AccessibilityEvent.TYPE_VIEW_ACCESSIBILITY_FOCUSED && it.packageName == context.packageName },
                    5000)
                check(event.source == first)
            }
            for (set in 1..2) {
                val current = node(logNextLabel)
                check(current.refresh() && current.isAccessibilityFocused) { "Log next lost focus before set $set" }
                check(current.performAction(AccessibilityNodeInfo.ACTION_CLICK))
                // Allow the rest service to start and any system permission dialog to take focus.
                SystemClock.sleep(800)
                check(automation.rootInActiveWindow?.packageName?.toString() == context.packageName)
                val next = node(logNextLabel)
                check(next == current && next.refresh() && next.isEnabled)
                if (Build.VERSION.SDK_INT >= 30) check(next.stateDescription?.toString() == setTitle(set + 1))
                var nativeFocused = false
                test.runOnMainSync {
                    nativeFocused = host.page.findViewWithTag<View>("workout-log-next")
                        .createAccessibilityNodeInfo().isAccessibilityFocused
                    check(TimerState.running && TimerState.kind == "rest")
                    check(WorkoutDraft.load(host)?.exercises?.single()?.sets?.get(set - 1)?.done == true)
                }
                check(nativeFocused && next.isAccessibilityFocused) {
                    val focused = automation.findFocus(AccessibilityNodeInfo.FOCUS_ACCESSIBILITY)
                    "Focus after set $set: native=$nativeFocused, node=${next.isAccessibilityFocused}, " +
                        "active=${focused?.contentDescription ?: focused?.text}"
                }
                check(notifications.areNotificationsEnabled() == notificationsEnabled)
            }
            val rest = host.getString(R.string.workout_rest_edit_named, "Fixture row", clock(60_000L))
            test.runOnMainSync {
                val control = host.page.findViewWithTag<View>("workout-rest-edit-0")
                control.requestRectangleOnScreen(Rect(0, 0, control.width, control.height), true)
            }
            check(node(rest).performAction(AccessibilityNodeInfo.ACTION_CLICK))
            node(host.getString(R.string.workout_rest_save))
            val enable = host.getString(R.string.workout_rest_enable_notifications)
            if (notificationsEnabled) check(findControl(enable) == null)
            else check(node(enable).isEnabled)
            check(node(host.getString(android.R.string.cancel)).performAction(AccessibilityNodeInfo.ACTION_CLICK))
        } finally {
            test.runOnMainSync { host.timerCommand(TimerService.STOP); host.finish() }
        }
    }
}
