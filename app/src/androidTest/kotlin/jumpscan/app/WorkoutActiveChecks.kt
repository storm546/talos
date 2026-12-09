package jumpscan.app

import android.app.Instrumentation
import android.content.Intent
import android.graphics.Rect
import android.os.Build
import android.os.Bundle
import android.os.SystemClock
import android.view.View
import android.view.accessibility.AccessibilityNodeInfo
import android.widget.Button
import android.widget.EditText
import android.widget.TextView
import org.json.JSONObject
import java.time.OffsetDateTime
import java.time.ZoneOffset
import java.util.UUID

/** Logging uses the editable row, follows superset rounds, and keeps rest adjustments within the running timer. */
internal fun workoutActiveChecks(test: Instrumentation) {
    val context = test.targetContext
    val account = context.getSharedPreferences("account", 0)
    val workout = context.getSharedPreferences("workout", 0)
    if (Build.VERSION.SDK_INT >= 33) test.uiAutomation.grantRuntimePermission(context.packageName, android.Manifest.permission.POST_NOTIFICATIONS)
    withTestPreferences(account, workout) {
        account.edit().clear().putString("server", "http://127.0.0.1:9").putString("token", "active-workout-fixture")
            .putLong("user_id", 46_726L).commit()
        workout.edit().putInt("rest_21", 90).putInt("rest_22", 75).commit()
        var host = test.startActivitySync(Intent(context, MainActivity::class.java)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)) as MainActivity
        val fixture = WorkoutDraft(UUID.randomUUID().toString(), OffsetDateTime.now(ZoneOffset.UTC).withNano(0).toString(),
            todayLocal(), "Superset fixture", null, null, "", mutableListOf(
                LiftExercise(21, "Cable row", 90, 1, null, mutableListOf(LiftSet("1001", "", previous = "25 × 8"), LiftSet("25", "8"))),
                LiftExercise(22, "Split squat", 75, 1, null, mutableListOf(LiftSet("", "10"))),
                LiftExercise(23, "Push-up", 45, null, null, mutableListOf(LiftSet("", "12")))))
        fun <V : View> find(tag: String): V = checkNotNull(host.window.decorView.findViewWithTag<V>(tag)) { "Missing $tag" }
        fun click(tag: String) = test.runOnMainSync { check(find<View>(tag).performClick()) }
        fun next(name: String, set: Int, total: Int) = test.runOnMainSync {
            check(find<TextView>("workout-next-set").text.toString() == host.getString(R.string.workout_next_set, name, set, total))
        }
        fun saved() = checkNotNull(WorkoutDraft.load(host))
        fun sheetNode(predicate: (AccessibilityNodeInfo) -> Boolean): AccessibilityNodeInfo {
            fun findIn(root: AccessibilityNodeInfo?): AccessibilityNodeInfo? {
                if (root == null || predicate(root)) return root
                return (0 until root.childCount).firstNotNullOfOrNull { findIn(root.getChild(it)) }
            }
            repeat(50) {
                findIn(test.uiAutomation.rootInActiveWindow)?.let { return it }
                SystemClock.sleep(80)
            }
            error("Missing rest editor control")
        }
        fun setRestValue(value: String) {
            val input = sheetNode { it.isEditable }
            check(input.performAction(AccessibilityNodeInfo.ACTION_SET_TEXT, Bundle().apply {
                putCharSequence(AccessibilityNodeInfo.ACTION_ARGUMENT_SET_TEXT_CHARSEQUENCE, value)
            }))
        }
        fun sheetClick(label: Int) {
            val name = host.getString(label)
            val node = sheetNode { it.isClickable && it.text?.toString()?.equals(name, ignoreCase = true) == true }
            check(node.performAction(AccessibilityNodeInfo.ACTION_CLICK))
            test.waitForIdleSync()
        }
        fun until(condition: () -> Boolean) {
            val until = SystemClock.uptimeMillis() + 5000
            do {
                var met = false
                test.runOnMainSync { met = condition() }
                if (met) return
                SystemClock.sleep(60)
            } while (SystemClock.uptimeMillis() < until)
            error("Timed out waiting for workout rest")
        }
        try {
            test.runOnMainSync {
                WorkoutDraft.save(host, fixture)
                host.workoutActive()
                check(find<Button>("workout-log-next").minHeight >= host.dp(48))
                check(find<View>("workout-finish").isShown && !find<View>("workout-finish").isEnabled)
                check(find<TextView>("workout-next-previous").text == host.getString(R.string.workout_prev_target, "25 × 8"))
            }
            next("Cable row", 1, 2)
            click("workout-log-next")
            test.runOnMainSync {
                val reps = find<EditText>("workout-reps-0-0")
                check(reps.hasFocus() && reps.error == host.getString(R.string.workout_reps_range))
                check(!saved().exercises[0].sets[0].done)
                reps.setText("8")
            }
            SystemClock.sleep(750)
            click("workout-log-next")
            test.runOnMainSync {
                val load = find<EditText>("workout-load-0-0")
                check(load.hasFocus() && load.error == host.getString(R.string.workout_load_range))
                check(!saved().exercises[0].sets[0].done)
                load.setText("25.5")
                check(find<TextView>("workout-next-target").text == host.getString(R.string.workout_next_target, 8, host.kgText(25.5)))
            }
            SystemClock.sleep(750)
            // A second quick tap must not silently log the next partner.
            click("workout-log-next")
            click("workout-log-next")
            next("Split squat", 1, 1)
            test.runOnMainSync {
                val done = saved().exercises
                check(done[0].sets[0].done && !done[1].sets[0].done)
                check(!TimerState.running)
                check(find<View>("workout-finish").isEnabled)
                val tick = find<View>("workout-set-0-0")
                check(tick.isSelected && tick.contentDescription == host.getString(R.string.workout_undo_set_named, 1, "Cable row"))
            }
            SystemClock.sleep(750)
            click("workout-log-next")
            next("Cable row", 2, 2)
            until { TimerState.running && TimerState.kind == "rest" && find<Button>("workout-rest-more").isShown }
    until {
        val countdown = find<TextView>("workout-rest-countdown")
        val bounds = Rect()
        countdown.text.isNotBlank() && countdown.width > 0 &&
            countdown.getGlobalVisibleRect(bounds) && bounds.width() == countdown.width
    }
            var before = 0L
            test.runOnMainSync { before = TimerState.phaseEnd }
            click("workout-rest-more")
            until { TimerState.phaseEnd == before + 15_000L }
            check(saved().exercises.map { it.rest } == listOf(90, 75, 45))
            check(workout.getInt("rest_22", -1) == 75)
            test.runOnMainSync {
                check(find<Button>("workout-rest-edit-0").minHeight >= host.dp(48))
                before = TimerState.phaseEnd
            }
            click("workout-rest-edit-0")
            setRestValue("901")
            sheetClick(R.string.workout_rest_save)
            check(sheetNode { it.isEditable }.error?.toString() == host.getString(R.string.workout_rest_range))
            check(saved().exercises[0].rest == 90)
            setRestValue("40")
            sheetClick(R.string.workout_rest_save)
            check(saved().exercises[0].rest == 40 && host.workoutRestSeconds(21, "strength") == 90)
            test.runOnMainSync { check(TimerState.phaseEnd == before) }

            click("workout-rest-edit-0")
            setRestValue("55")
            sheetClick(R.string.workout_rest_remember)
            sheetClick(R.string.workout_rest_save)
            check(saved().exercises[0].rest == 55 && host.workoutRestSeconds(21, "strength") == 55)
            check(host.workoutRestSeconds(21, "strength", JSONObject().put("rest_s", 120)) == 120)
            check(host.workoutRestSeconds(21, "strength", JSONObject().put("rest_s", 0)) == 0)
            check(host.workoutRestSeconds(21, "strength", JSONObject().put("rest_s", JSONObject.NULL)) == 55)
            test.runOnMainSync { check(TimerState.phaseEnd == before) }
            click("workout-set-0-0")
            next("Cable row", 1, 2)
            test.runOnMainSync {
                check(!saved().exercises[0].sets[0].done && saved().exercises[1].sets[0].done)
                val tick = find<View>("workout-set-0-0")
                check(!tick.isSelected && tick.contentDescription == host.getString(R.string.workout_log_set_named, 1, "Cable row"))
            }
            val monitor = test.addMonitor(MainActivity::class.java.name, null, false)
            try {
                test.runOnMainSync { host.recreate() }
                val restored = test.waitForMonitorWithTimeout(monitor, 6000) as? MainActivity
                check(restored != null && restored !== host)
                host = restored
            } finally { test.removeMonitor(monitor) }
            next("Cable row", 1, 2)
            check(fixture.clientId == saved().clientId && saved().exercises[0].rest == 55)
            check(host.workoutRestSeconds(21, "strength") == 55)
            click("workout-log-next")
            until { TimerState.startedAt + 55_000L == TimerState.phaseEnd }
            test.runOnMainSync {
                account.edit().putLong("user_id", 46_728L).commit()
                check(host.workoutRestSeconds(21, "strength") == 90)
                account.edit().putLong("user_id", 46_726L).putString("server", "http://127.0.0.1:8").commit()
                check(host.workoutRestSeconds(21, "strength") == 90)
                account.edit().putString("server", "http://127.0.0.1:9").commit()
                check(host.workoutRestSeconds(21, "strength") == 55)
            }
            check(workout.getInt("rest_21", -1) == 90)
        } finally {
            test.runOnMainSync { host.timerCommand(TimerService.STOP); host.finish() }
        }
    }
}
